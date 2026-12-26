#!/usr/bin/env bash
# Install the workshop extensions for the current user's VS Code profile.
# Optional code CLI arguments support isolated preparation checks, for example:
# bash utils/linux/install_vscode_extensions.sh --extensions-dir /tmp/remus-extensions
set -euo pipefail

export NODE_NO_WARNINGS=1
command -v code >/dev/null || { printf '%s\n' 'VS Code command "code" is missing from PATH.' >&2; exit 1; }
if ! installed=$(code "$@" --list-extensions 2>&1); then
    printf '%s\n' "$installed" >&2
    exit 1
fi
# Some remote VS Code commands silently fall back to the current profile.
if (($#)) && grep -Eqi 'ignoring option|not supported|unknown option' <<< "$installed"; then
    printf '%s\n' 'VS Code rejected the requested profile options. No extensions were changed.' >&2
    exit 1
fi

install_extension() {
    code "$@" --install-extension "$extension" --force
}

remove_extension_if_present() {
    if grep -Fxiq -- "$extension" <<< "${installed//$'\r'/}"; then
        code "$@" --uninstall-extension "$extension" --force
    fi
}

for extension in anthropic.claude-code charliermarsh.ruff davidanson.vscode-markdownlint ms-python.debugpy; do
    install_extension "$@"
done
extension=ms-python.isort
remove_extension_if_present "$@"
for extension in ms-python.python ms-python.vscode-pylance oderwat.indent-rainbow \
    streetsidesoftware.code-spell-checker tomoki1207.pdf usernamehw.errorlens; do
    install_extension "$@"
done

# The Python extension pack can add Python Environments during installation.
extension=ms-python.vscode-python-envs
installed=$(code "$@" --list-extensions)
remove_extension_if_present "$@"
installed=$(code "$@" --list-extensions)
if grep -Fxiq -- "$extension" <<< "${installed//$'\r'/}"; then
    printf '%s\n' 'Python Environments is still installed.' >&2
    exit 1
fi
printf '%s\n' 'Verified that Python Environments is absent from the VS Code profile.'
