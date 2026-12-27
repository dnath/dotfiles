# dotfiles

## Pre-requisites

### For MacOS

1. Install xcode from the App store.
2. Install xcode CLI.

    ```shell
    xcode-select --install
    ```

3. Accept xcode license

    ```shell
    sudo xcodebuild -license
    ```

4. Install `git`.

   > For MacOS, `git --version` will trigger the UI dialog for installation, if
   > not installed already.
   >
   > You may also use `brew` to install `git`.

5. Install [brew](/doc/brew_setup.md) and install some useful brew packages
   following the instructions there.

6. Install [iTerm2](https://iterm2.com/downloads.html).
7. Install [Powerline Fonts](https://github.com/powerline/fonts).
8. Install dark solarized theme for iTerm2 & terminal.

   NOTE: Solarized theme may come already installed in iTerm2.

### For Linux

1. Update package list

    ```shell
    sudo apt update
    ```

2. Install `wget`, `stow`, `git`, `zsh` and `vim`.

    ```shell
    sudo apt install --assume-yes wget stow git-all zsh vim
    sudo apt install --assume-yes --fix-broken
    ```

3. Install dark solarized theme for terminal.
4. Install [Powerline Fonts](https://github.com/powerline/fonts)

    ```shell
    sudo apt-get install --assume-yes fonts-powerline
    ```

### Common Steps

1. Set `zsh` as default.

    ```shell
    sudo chsh -s $(which zsh) $USER
    ```

2. Install more file editors:
   1. Install [Sublime and its packages](/doc/sublime_setup.md).
   2. Install [Visual Studio Code](/doc/visual_studio_code_setup.md).

3. Install [python, pip and related packages](/doc/python_setup.md).
4. Install and customize [vim](/doc/vim_setup.md)

## Installation

1. Before installing you may want to cleanup any straggler `.*rc` files like:

    ```shell
    rm -f ~/.bashrc ~/.zshrc
    ```

2. Clone and install dotfiles:

    > __Optional__ : Setup [Github SSH keys](https://docs.github.com/en/authentication/connecting-to-github-with-ssh/adding-a-new-ssh-key-to-your-github-account).
    > You can also use 1Password to
    > [create the SSH key pair](https://www.1password.dev/ssh/manage-keys/#generate-an-ssh-key).

    ```shell
    mkdir -p git
    cd git

    git clone --recursive git@github.com:dnath/dotfiles.git
    ```

    > Alternatively use
    > `git clone --recursive  https://github.com/dnath/dotfiles` if keys are
    > not set up.

    To install, run:

    ```shell
    cd dotfiles
    stow -vt ~ .
    ```

### Optional Steps

1. Customize terminal prompt for [zsh](/ohmyzsh_more/agnoster_mod.zsh-theme)
   or [bash](.bash/prompt.bash).
2. [Convert JPEGs to HEIC on macOS](doc/to_heic.md).
3. [Convert HEICs to JPEG on macOS](doc/heic2jpeg.md).
4. [Set up machine-specific git config and commit signing](doc/git_guide.md#machine-specific-config).

## FAQs

### How to delink dotfiles?

```shell
cd ${REPO}
stow -Dvt ~ .
```

## TODOs

1. Autoformatter for py, c, cc, js, java, html, md, go, rb.
2. Auto test and presubmit
3. short links

## Appendix

Whenever Linux is referred, a Debian based disribution is assumed.
