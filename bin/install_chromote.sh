#!/usr/bin/env bash
#
# Set up a headless Chrome Remote Desktop ("chromote") host with an Xfce
# desktop on a fresh Ubuntu install: a cloud VM or a physical machine.
# See doc/headless_chromote_setup.md for the manual steps this automates.
#
# Usage:
#
#   wget -qO install_chromote.sh https://raw.githubusercontent.com/dnath/dotfiles/master/bin/install_chromote.sh
#   bash install_chromote.sh

set -Eeuo pipefail

readonly CRD_DEB_URL=https://dl.google.com/linux/direct/chrome-remote-desktop_current_amd64.deb
readonly CHROME_DEB_URL=https://dl.google.com/linux/direct/google-chrome-stable_current_amd64.deb
readonly CRD_DIR=/opt/google/chrome-remote-desktop
readonly CRD_SESSION_FILE=/etc/chrome-remote-desktop-session
readonly HEADLESS_URL=https://remotedesktop.google.com/headless
readonly REDIRECT_URL=https://remotedesktop.google.com/_/oauthredirect
readonly APT_LOCK_TIMEOUT=600

usage() {
    printf 'Usage: %s [OPTIONS]\n\n' "${0##*/}"
    printf 'Install Chrome Remote Desktop, an Xfce desktop and Chrome on Ubuntu, then\n'
    printf 'register this machine as a headless remote desktop host.\n\n'
    printf '  -c, --code CODE      Authorization code from %s.\n' "$HEADLESS_URL"
    printf '                       The whole start-host command it shows also works.\n'
    printf '                       Codes are short-lived, so by default the script\n'
    printf '                       prompts for one once installation has finished.\n'
    printf '  -p, --pin PIN        Remote desktop PIN, at least 6 digits. Prompted for\n'
    printf '                       if omitted, which keeps it out of shell history.\n'
    printf '  -n, --name NAME      Host name shown in Chrome Remote Desktop.\n'
    printf '                       Default: the hostname.\n'
    printf '  -u, --upgrade        Run apt-get upgrade before installing.\n'
    printf '      --no-desktop     Skip installing and configuring Xfce.\n'
    printf '      --no-browser     Skip installing the Chrome browser.\n'
    printf '      --no-register    Install only; register the host later yourself.\n'
    printf '  -l, --log FILE       Log file. Default: ~/install_chromote.log.\n'
    printf '  -v, --verbose        Also stream command output to the terminal.\n'
    printf '  -h, --help           Show this message.\n'
}

code=
pin=
host_name=
upgrade=0
install_desktop=1
install_browser=1
register=1
log_file=$HOME/install_chromote.log
verbose=0
work_dir=
sudo_keepalive_pid=
current_step=

# Logging

log() {
    local level=$1 color=
    shift
    printf '%s [%s] %s\n' "$(date '+%F %T')" "$level" "$*" >>"$log_file"
    if [[ -t 2 ]]; then
        case $level in
            INFO) color=$'\e[32m' ;;
            WARN) color=$'\e[33m' ;;
            ERROR) color=$'\e[31m' ;;
        esac
        printf '%s==> %s\e[0m\n' "$color" "$*" >&2
    else
        printf '==> [%s] %s\n' "$level" "$*" >&2
    fi
}

die() {
    if [[ -s $log_file ]]; then
        printf '\n--- last 20 lines of %s ---\n' "$log_file" >&2
        tail -n 20 "$log_file" >&2
        printf -- '---\n\n' >&2
    fi
    log ERROR "$*"
    if [[ -n $current_step ]]; then
        log ERROR "Failed during: $current_step"
    fi
    log ERROR "Aborted. Full log: $log_file"
    exit 1
}

step() {
    current_step=$1
    log INFO "$1"
}

# Runs a command with its output in the log, and aborts if it fails.
run() {
    local status=0
    printf '+ %s\n' "$*" >>"$log_file"
    if ((verbose)); then
        "$@" </dev/null 2>&1 | tee -a "$log_file" || status=$?
    else
        "$@" </dev/null >>"$log_file" 2>&1 || status=$?
    fi
    if ((status != 0)); then
        die "Command failed (exit $status): $*"
    fi
}

apt_get() {
    run sudo env DEBIAN_FRONTEND=noninteractive apt-get \
        -o DPkg::Lock::Timeout="$APT_LOCK_TIMEOUT" \
        -o Acquire::Retries=3 \
        -o Dpkg::Options::=--force-confdef \
        -o Dpkg::Options::=--force-confold \
        --assume-yes "$@"
}

download() {
    local url=$1 dest=$2
    run wget --tries=3 --timeout=30 --progress=dot:giga -O "$dest" "$url"
    [[ -s $dest ]] || die "Downloaded file is empty: $dest"
}

cleanup() {
    if [[ -n $sudo_keepalive_pid ]]; then
        pkill -P "$sudo_keepalive_pid" 2>/dev/null || true
        kill "$sudo_keepalive_pid" 2>/dev/null || true
    fi
    if [[ -n $work_dir ]]; then
        rm -rf -- "$work_dir"
    fi
}

on_error() {
    die "Unexpected failure (exit $1) at line $2: $3"
}

# Accepts a bare code or the whole start-host command from the headless page.
extract_code() {
    local input=$1
    local quoted='--code="([^"]+)"' bare='--code=([^[:space:]"]+)'
    if [[ $input =~ $quoted || $input =~ $bare ]]; then
        printf '%s\n' "${BASH_REMATCH[1]}"
    else
        input=${input//[[:space:]]/}
        input=${input#\"}
        input=${input%\"}
        printf '%s\n' "$input"
    fi
}

valid_pin() {
    [[ $1 =~ ^[0-9]{6,}$ ]]
}

# /dev/tty can be readable without a controlling terminal, so try opening it.
have_tty() {
    { : </dev/tty; } 2>/dev/null
}

crd_service_active() {
    systemctl is-active --quiet "chrome-remote-desktop@$(id -un).service" ||
        systemctl is-active --quiet chrome-remote-desktop.service
}

parse_arguments() {
    while (($#)); do
        case $1 in
            -c | --code | -p | --pin | -n | --name | -l | --log)
                if (($# < 2)); then
                    printf 'Error: %s requires a value.\n' "$1" >&2
                    usage >&2
                    exit 1
                fi
                case $1 in
                    -c | --code) code=$2 ;;
                    -p | --pin) pin=$2 ;;
                    -n | --name) host_name=$2 ;;
                    -l | --log) log_file=$2 ;;
                esac
                shift 2
                ;;
            --code=*) code=${1#*=} && shift ;;
            --pin=*) pin=${1#*=} && shift ;;
            --name=*) host_name=${1#*=} && shift ;;
            --log=*) log_file=${1#*=} && shift ;;
            -u | --upgrade) upgrade=1 && shift ;;
            --no-desktop) install_desktop=0 && shift ;;
            --no-browser) install_browser=0 && shift ;;
            --no-register) register=0 && shift ;;
            -v | --verbose) verbose=1 && shift ;;
            -h | --help)
                usage
                exit 0
                ;;
            *)
                printf 'Error: unknown option: %s\n' "$1" >&2
                usage >&2
                exit 1
                ;;
        esac
    done

    if [[ -n $pin ]] && ! valid_pin "$pin"; then
        printf 'Error: --pin must be at least 6 digits.\n' >&2
        exit 1
    fi
    if [[ -n $code ]]; then
        code=$(extract_code "$code")
    fi
}

init_log() {
    if ! touch -- "$log_file" 2>/dev/null; then
        printf 'Error: cannot write log file %s\n' "$log_file" >&2
        exit 1
    fi
    log_file=$(cd -- "$(dirname -- "$log_file")" && pwd)/$(basename -- "$log_file")
    printf '\n===== %s: %s started =====\n' "$(date '+%F %T')" "${0##*/}" >>"$log_file"
}

# Steps

check_prerequisites() {
    step 'Checking prerequisites'

    [[ $(uname -s) == Linux ]] || die 'Only Linux is supported.'
    if ((EUID == 0)); then
        die 'Run this as the regular user that will own the desktop session,' \
            'not as root. It uses sudo where needed.'
    fi

    local cmd
    for cmd in sudo apt-get dpkg systemctl wget; do
        command -v "$cmd" >/dev/null || die "Required command not found: $cmd"
    done

    if [[ -r /etc/os-release ]]; then
        # shellcheck disable=SC1091
        local os_id os_name
        os_id=$(. /etc/os-release && printf '%s' "${ID:-}")
        os_name=$(. /etc/os-release && printf '%s' "${PRETTY_NAME:-unknown}")
        log INFO "Detected $os_name"
        [[ $os_id == ubuntu ]] || log WARN "This script targets Ubuntu; continuing on '$os_id' anyway."
    fi

    local arch
    arch=$(dpkg --print-architecture)
    if [[ $arch != amd64 ]]; then
        die "Chrome Remote Desktop only ships for amd64, but this machine is $arch." \
            'Use an x86_64 machine; arm64 VMs and boards are not supported.'
    fi

    if ! sudo -n true 2>/dev/null; then
        log WARN 'sudo needs a password.'
        sudo -v || die 'sudo access is required.'
        # Installs can outlast sudo's credential cache (15 minutes by
        # default), so refresh it until the script exits.
        # Detached from stdio so it can't hold the terminal or a pipe open.
        while kill -0 "$$" 2>/dev/null; do
            sudo -n true || true
            sleep 60
        done </dev/null >/dev/null 2>&1 &
        sudo_keepalive_pid=$!
    fi

    if ((register)) && [[ -z $code || -z $pin ]] && ! have_tty; then
        die 'No terminal to prompt on. Pass --code and --pin, or --no-register.'
    fi
}

wait_for_boot() {
    # Cloud images run cloud-init on first boot, and any fresh install may be
    # running unattended-upgrades; both hold the dpkg lock. apt_get also
    # waits on the lock, which covers machines without cloud-init.
    if command -v cloud-init >/dev/null; then
        step 'Waiting for cloud-init to finish first-boot setup'
        local status=0
        sudo cloud-init status --wait </dev/null >>"$log_file" 2>&1 || status=$?
        if ((status != 0)); then
            log WARN "cloud-init reported a problem (exit $status); continuing."
        fi
    fi
}

install_base_packages() {
    step 'Updating package lists'
    apt_get update

    if ((upgrade)); then
        step 'Upgrading installed packages (this can take a few minutes)'
        apt_get upgrade
    fi

    step 'Installing base packages'
    apt_get install wget ca-certificates

    step 'Checking that dl.google.com is reachable'
    if ! wget -q --spider --tries=2 --timeout=15 "$CRD_DEB_URL" </dev/null >>"$log_file" 2>&1; then
        die "Cannot reach $CRD_DEB_URL." \
            'Check outbound HTTPS (TCP 443), including any firewall or cloud security group.'
    fi

    work_dir=$(mktemp -d)
    # Let apt's unprivileged _apt user read the downloaded .deb files.
    chmod 755 "$work_dir"
}

install_crd() {
    step 'Installing Chrome Remote Desktop'
    local deb=$work_dir/chrome-remote-desktop.deb
    download "$CRD_DEB_URL" "$deb"
    chmod 644 "$deb"
    # apt resolves the package's dependencies, unlike a bare dpkg --install.
    apt_get install "$deb"
    [[ -x $CRD_DIR/start-host ]] || die "Install finished but $CRD_DIR/start-host is missing."

    run sudo usermod -a -G chrome-remote-desktop "$(id -un)"
}

install_desktop_environment() {
    step 'Installing the Xfce desktop (this can take a few minutes)'
    apt_get install xfce4 xfce4-goodies dbus-x11 xscreensaver

    step 'Configuring Chrome Remote Desktop to start Xfce'
    printf '+ write %s\n' "$CRD_SESSION_FILE" >>"$log_file"
    printf 'exec /etc/X11/Xsession /usr/bin/xfce4-session\n' |
        sudo tee "$CRD_SESSION_FILE" >>"$log_file" 2>&1 ||
        die "Could not write $CRD_SESSION_FILE"

    # No display is attached, so a display manager only gets in the way.
    if systemctl cat lightdm.service >/dev/null 2>&1; then
        run sudo systemctl disable lightdm.service
    fi
}

install_chrome_browser() {
    step 'Installing the Chrome browser'
    local deb=$work_dir/google-chrome-stable.deb
    download "$CHROME_DEB_URL" "$deb"
    chmod 644 "$deb"
    apt_get install "$deb"
    command -v google-chrome >/dev/null || die 'Install finished but google-chrome is missing.'
}

prompt_for_code() {
    local input
    {
        printf '\nNow authorize this host:\n'
        printf '  1. On your laptop, open %s\n' "$HEADLESS_URL"
        printf '  2. Click Begin > Next > Authorize.\n'
        printf '  3. Copy the Debian Linux command it shows.\n\n'
    } >/dev/tty
    while [[ -z $code ]]; do
        # No -r, so a command pasted with trailing backslashes is joined
        # into one line.
        # shellcheck disable=SC2162
        read -p 'Paste the command or just its --code value: ' input </dev/tty || die 'No code entered.'
        code=$(extract_code "$input")
    done
}

prompt_for_pin() {
    local confirm
    while [[ -z $pin ]]; do
        read -rsp 'Choose a PIN of at least 6 digits: ' pin </dev/tty || die 'No PIN entered.'
        printf '\n' >/dev/tty
        if ! valid_pin "$pin"; then
            printf 'The PIN must be at least 6 digits.\n' >/dev/tty
            pin=
            continue
        fi
        read -rsp 'Enter the PIN again: ' confirm </dev/tty || die 'No PIN entered.'
        printf '\n' >/dev/tty
        if [[ $confirm != "$pin" ]]; then
            printf 'The PINs do not match.\n' >/dev/tty
            pin=
        fi
    done
}

register_host() {
    step 'Registering this machine as a remote desktop host'

    if compgen -G "$HOME/.config/chrome-remote-desktop/host#*.json" >/dev/null; then
        log WARN 'This machine is already registered; registering again replaces it.'
    fi

    [[ -n $code ]] || prompt_for_code
    [[ -n $pin ]] || prompt_for_pin
    [[ $code == 4/* ]] || log WARN "The code doesn't look like one from $HEADLESS_URL; trying it anyway."

    log INFO "Registering as '$host_name'"
    # Keep the code and PIN out of the log.
    printf '+ DISPLAY= %s/start-host --code=<redacted> --redirect-url=%s --name=%s --pin=<redacted>\n' \
        "$CRD_DIR" "$REDIRECT_URL" "$host_name" >>"$log_file"
    local status=0
    DISPLAY= "$CRD_DIR/start-host" \
        --code="$code" \
        --redirect-url="$REDIRECT_URL" \
        --name="$host_name" \
        --pin="$pin" \
        </dev/null 2>&1 | tee -a "$log_file" || status=$?
    if ((status != 0)); then
        die "start-host failed (exit $status). Codes are single-use and expire within" \
            "minutes, so get a fresh one from $HEADLESS_URL and re-run this script."
    fi

    step 'Checking that the Chrome Remote Desktop service is running'
    local attempt
    for attempt in {1..10}; do
        crd_service_active && return 0
        sleep 2
    done
    die 'The chrome-remote-desktop service is not running.' \
        "See: journalctl -u chrome-remote-desktop@$(id -un)"
}

print_summary() {
    current_step=
    log INFO 'Done.'
    if ((register)); then
        printf '\nConnect from https://remotedesktop.google.com/access as "%s".\n' "$host_name"
    else
        printf '\nTo register this host, get a command from %s,\n' "$HEADLESS_URL"
        printf 'run it here, or re-run this script without --no-register.\n'
    fi
    printf 'This machine needs outbound TCP 443 and TCP/UDP 3478; no inbound ports.\n'
    printf 'Log: %s\n' "$log_file"
}

main() {
    parse_arguments "$@"
    host_name=${host_name:-$(hostname)}
    init_log

    trap 'on_error "$?" "$LINENO" "$BASH_COMMAND"' ERR
    trap cleanup EXIT
    trap 'log ERROR "Interrupted. Full log: $log_file"; exit 130' INT TERM

    check_prerequisites
    wait_for_boot
    install_base_packages
    install_crd
    if ((install_desktop)); then
        install_desktop_environment
    fi
    if ((install_browser)); then
        install_chrome_browser
    fi
    if ((register)); then
        register_host
    fi
    print_summary
}

# Everything runs from main so the whole script is parsed before any of it
# runs, which keeps `wget -qO- ... | bash` safe.
main "$@"
