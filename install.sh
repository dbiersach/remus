#!/usr/bin/env bash
# Install Remus on x86-64 Linux. Use --student only in a fresh classroom clone
set -euo pipefail

fail() { printf '%s\n' "$*" >&2; exit 1; }
usage() {
    cat <<'HELP'
Usage: bash install.sh [--student | --repair] [options]
  --student                Delete local Python engines, Git history and private
                           materials after installation in a fresh classroom clone.
  --repair                 Update only the Lucas Chess entries using .venv.
  --dry-run                Preview without making changes.
  --lucas-dir PATH         Lucas installation containing bin/LucasR (default: ~/LucasChessR).
  --lucas-config-dir PATH  Initialized __Config__ folder, for custom user data.
  --extensions-dir PATH    Isolated VS Code extension directory for testing.
  --user-data-dir PATH     Isolated VS Code user-data directory for testing.
  --help                   Show this help.

Run with Lucas Chess initialized and closed.
Requires Bash, uv, VS Code's code command, and procps (pgrep).
Missing native engines are built sequentially with Cargo and a C toolchain.
Native engines live in rust_engines/linux/RemusN/remusN (N = 5 through 8).
Windows executables are not used. No games are started.
HELP
}

[[ ! -L ${BASH_SOURCE[0]} ]] || fail 'Run the actual setup script, not a symbolic link.'
workshop_root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)

parse_install_options() {
    dry_run=false
    student=false
    repair=false
    lucas_dir=$HOME/LucasChessR
    lucas_config_dir=
    code_arguments=()
    while (($#)); do
        case "$1" in
            --student) student=true; shift ;;
            --repair) repair=true; shift ;;
            --dry-run) dry_run=true; shift ;;
            --help|-h) usage; exit 0 ;;
            --lucas-dir|--lucas-config-dir|--extensions-dir|--user-data-dir)
                (($# >= 2)) && [[ -n $2 ]] || fail "Missing value for $1"
                case "$1" in
                    --lucas-dir) lucas_dir=$2 ;;
                    --lucas-config-dir) lucas_config_dir=$2 ;;
                    *) code_arguments+=("$1" "$2") ;;
                esac
                shift 2 ;;
            *) fail "Unknown option: $1. Use --help." ;;
        esac
    done
}

install_extensions() {
    local installed extension
    local -a failed=()
    echo 'Checking VS Code extensions ...'
    if ! installed=$(code "${code_arguments[@]}" --list-extensions 2>&1); then
        printf '%s\n' "$installed" >&2
        exit 1
    fi
    # Some remote VS Code commands silently fall back to the current profile
    if ((${#code_arguments[@]})) && grep -Eqi 'ignoring option|not supported|unknown option' <<< "$installed"; then
        printf '%s\n' 'VS Code rejected the requested profile options. No extensions were changed.' >&2
        exit 1
    fi
    local -a extensions=(
        anthropic.claude-code
        charliermarsh.ruff
        davidanson.vscode-markdownlint
        ms-python.debugpy
        ms-python.python
        ms-python.vscode-pylance
        oderwat.indent-rainbow
        streetsidesoftware.code-spell-checker
        tomoki1207.pdf
        usernamehw.errorlens
    )
    for extension in "${extensions[@]}"; do
        if grep -Fxiq -- "$extension" <<< "${installed//$'\r'/}"; then
            continue
        fi
        code "${code_arguments[@]}" --install-extension "$extension" --force || failed+=("$extension")
    done
    ((${#failed[@]} == 0)) || fail "Could not install ${failed[*]}. Check your connection and rerun this script."

    # Installing Python can also install Python Environments
    installed=$(code "${code_arguments[@]}" --list-extensions)
    for extension in ms-python.isort ms-python.vscode-python-envs; do
        if grep -Fxiq -- "$extension" <<< "${installed//$'\r'/}"; then
            code "${code_arguments[@]}" --uninstall-extension "$extension" --force
        fi
    done
}

# Arguments identify the paths reserved for classroom cleanup
install_remus() {
    local path cleanup number
    local -a launchers
    [[ $(uname -s) == Linux && $(uname -m) == x86_64 ]] || fail 'Run setup on x86-64 Linux.'
    ((EUID != 0)) || fail 'Run installation as your regular user, without sudo.'
    command -v pgrep >/dev/null || fail 'Install procps for the pgrep command.'
    if ! $repair; then
        command -v uv >/dev/null || fail 'Install uv from https://docs.astral.sh/uv/ and open a new terminal.'
        command -v code >/dev/null || fail 'Install VS Code and add code to PATH, then open a new terminal.'
    fi
    [[ -x $lucas_dir/bin/LucasR ]] || fail "Install native Lucas Chess or pass --lucas-dir PATH. Expected $lucas_dir/bin/LucasR."
    lucas_dir=$(realpath -e -- "$lucas_dir")
    if [[ -z $lucas_config_dir ]]; then
        [[ ! -f $lucas_dir/lc.folder && -z ${LUCASCHESS_HOME:-} ]] || fail 'Custom Lucas user data detected. Specify its __Config__ folder with --lucas-config-dir.'
        lucas_config_dir=$lucas_dir/UserData/__Config__
    fi
    [[ -d $lucas_config_dir ]] || fail 'Open Lucas Chess once to initialize its configuration, then close it.'
    lucas_config_dir=$(realpath -e -- "$lucas_config_dir")
    for path in "$lucas_dir" "$lucas_config_dir"; do
        for cleanup in "$@"; do
            [[ $path != "$cleanup" && $path != "$cleanup/"* ]] || fail "Lucas files must be outside cleanup targets: $path"
        done
    done
    assert_lucas_closed() {
        local status=0
        pgrep -f '(^|/)(LucasR|LucasR\.py)([[:space:]]|$)' >/dev/null || status=$?
        ((status == 1)) || fail 'Close Lucas Chess before setup (or resolve the process-check error).'
    }
    assert_lucas_closed

    cd -- "$workshop_root"
    if ! $repair; then
        echo 'Setting up the Remus workspace in .venv ...'
        uv sync --locked
        install_extensions
        bash "$workshop_root/utils/linux/build_linux_engines.sh" --missing-only
        for number in 1 2 3 4; do
            launchers=("$workshop_root/Day $number - "*/Remus"$number/remus$number.sh")
            ((${#launchers[@]} == 1)) && [[ -f ${launchers[0]} && ! -L ${launchers[0]} ]] || fail "Missing or ambiguous Remus$number launcher."
            chmod +x -- "${launchers[0]}"
        done
    fi
    [[ -x .venv/bin/python ]] || fail 'Missing .venv. Run bash install.sh first.'
    assert_lucas_closed
    .venv/bin/python -m utils.lucas_chess "$lucas_dir" "$lucas_config_dir"
}

# Resolve every cleanup target and reject links in any ancestor or descendant
check_child() {
    local relative=$1 path part resolved linked
    [[ -n $relative && $relative != /* ]] || fail "Invalid workshop path: $relative"
    path=$workshop_root
    local -a parts
    IFS=/ read -r -a parts <<< "$relative"
    for part in "${parts[@]}"; do
        [[ -n $part && $part != . && $part != .. ]] || fail "Invalid workshop path: $relative"
        path=$path/$part
        [[ ! -L $path ]] || fail "Cleanup refuses symbolic links: $path"
    done
    resolved=$(realpath -m -- "$path")
    [[ $resolved == "$workshop_root/"* ]] || fail "Path leaves the workshop clone: $path"
    if [[ -d $path ]]; then
        linked=$(find "$path" -type l -print -quit)
        [[ -z $linked ]] || fail "Cleanup refuses a folder containing symbolic links: $path"
    fi
}

parse_install_options "$@"
if $repair && $student; then
    fail 'Choose either --repair or --student.'
fi
if ! $student; then
    if $dry_run; then
        if ! $repair; then
            echo 'Preview: run uv sync --locked, install VS Code extensions and prepare Linux engines.'
        fi
        echo "Preview: register Remus1 through Remus8 in $lucas_dir."
    else
        install_remus
        echo 'Remus installation complete. Open Remus.code-workspace and check External engines in Lucas Chess.'
    fi
    exit 0
fi

# Only classroom copies lose Python solutions and Git history
shopt -s nullglob dotglob
check_child .workshop-student.json
[[ ! -e $workshop_root/.workshop-student.json ]] || fail 'Student setup has already run. Omit --student to keep student work.'
for required in pyproject.toml uv.lock .python-version Remus.code-workspace utils/lucas_chess.py utils/linux/build_linux_engines.sh; do
    check_child "$required"
    [[ -f $workshop_root/$required ]] || fail "Not a complete workshop clone: missing $required"
done
check_child rust_engines
cleanup_paths=()
for number in 1 2 3 4; do
    days=("$workshop_root/Day $number - "*)
    ((${#days[@]} == 1)) && [[ -d ${days[0]} ]] || fail "Expected one Day $number folder."
    relative=${days[0]#"$workshop_root/"}/Remus$number
    check_child "$relative"
    folder=$workshop_root/$relative
    for name in "Remus$number.md" "remus$number.bat" "remus$number.sh" "verify_remus$number.py"; do
        [[ -f $folder/$name ]] || fail "Missing supplied file: $folder/$name"
    done
    if ((number >= 2)); then
        [[ -f $folder/piece_square_tables.json ]] || fail "Missing supplied evaluation tables: $folder"
    fi
    if ((number >= 3)); then
        [[ -f $folder/opening_book.txt ]] || fail "Missing supplied opening book: $folder"
    fi
    for file in "$folder/"*.py; do
        [[ ${file##*/} == "verify_remus$number.py" ]] || cleanup_paths+=("$file")
    done
    [[ ! -e $folder/__pycache__ ]] || cleanup_paths+=("$folder/__pycache__")
done
private_names=(.venv-ft .pytest_cache .ruff_cache .git .archive instructor admin engines_student engines_instructor science_instructor tmp .github .githooks .claude .codex .agents AGENTS.md CLAUDE.md .gitignore .gitattributes)
for name in "${private_names[@]}"; do
    check_child "$name"
    [[ ! -e $workshop_root/$name ]] || cleanup_paths+=("$workshop_root/$name")
done
for path in "${cleanup_paths[@]}"; do
    check_child "${path#"$workshop_root/"}"
done

if $dry_run; then
    printf '%s\n' 'Preview: install Remus, then remove the following files and folders.'
    for path in "${cleanup_paths[@]}"; do
        printf 'Would remove: %s\n' "$path"
    done
    exit 0
fi

install_remus "${cleanup_paths[@]}"

# Check the entire removal list again before the first deletion
for path in "${cleanup_paths[@]}" "$workshop_root/.workshop-student.json"; do
    check_child "${path#"$workshop_root/"}"
done
for path in "${cleanup_paths[@]}"; do
    rm -rf -- "$path"
done
printf '%s\n' '{"prepared": true, "layout": 1}' > "$workshop_root/.workshop-student.json"
echo 'Workshop setup complete. Type the engine modules from the period screenshots.'
