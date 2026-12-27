# Git Guide

## Machine-specific config

The shared [.gitconfig](/.gitconfig) includes `~/.gitconfig.local`. Use that file
for settings that should not be committed or that differ between machines, such as
commit signing. It is not tracked, and `git` ignores the include if it is missing.

To add a setting:

```shell
git config --file ~/.gitconfig.local ${KEY} ${VALUE}
```

> `git config --global` writes to the tracked `.gitconfig` instead.

To check which file a setting comes from:

```shell
git config --show-origin --get ${KEY}
```

### Sign commits with an SSH key from 1Password

1. [Generate or import an SSH key](https://www.1password.dev/ssh/manage-keys/)
   in 1Password.
2. Follow [Sign Git commits with SSH](https://www.1password.dev/ssh/git-commit-signing/)
   to configure signing and register the public key as a signing key on GitHub.

   > Choose __Copy Snippet__ and paste it into `~/.gitconfig.local`. Avoid
   > __Edit Automatically__, as it changes the tracked `.gitconfig`.

3. Check that the latest commit is signed. This should print a match:

    ```shell
    git cat-file commit HEAD | grep "BEGIN SSH SIGNATURE"
    ```

## FAQs

### How to remove a `submodule` ?

To remove a submodule you need to:

- Delete the relevant section from the `.gitmodules` file.
- Stage the `.gitmodules` changes by running `git add .gitmodules`
- Delete the relevant section from `.git/config`.
- Run `git rm --cached ${path_to_submodule}` (no trailing slash).
- Run `rm -rf .git/modules/${path_to_submodule}` (no trailing slash).
- Commit `git commit -m "Removed submodule ..."`
- Delete the now untracked submodule files `rm -rf ${path_to_submodule}`

Ref: <https://gist.github.com/myusuf3/7f645819ded92bda6677>