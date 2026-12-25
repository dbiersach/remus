#!/usr/bin/env bash
# Install Remus on x86-64 Linux. Student setup also calls these functions.
set -euo pipefail

fail() { printf '%s\n' "$*" >&2; exit 1; }
usage() {
    printf 'Usage: bash utils/linux/%s [options]\n' "${0##*/}"
    if [[ ${0##*/} == setup_student.sh ]]; then
        printf '%s\n' 'WARNING: Deletes local Python engines, Git history, private materials and both student setup scripts.'
    fi
    cat <<'HELP'
Run with Lucas Chess initialized and closed.
  --dry-run                Preview without making changes.
  --lucas-dir PATH         Lucas installation containing bin/LucasR (default: ~/LucasChessR).
  --lucas-config-dir PATH  Initialized __Config__ folder, for custom user data.
  --extensions-dir PATH    Isolated VS Code extension directory for testing.
  --user-data-dir PATH     Isolated VS Code user-data directory for testing.
  --help                   Show this help.

Requires Bash, uv, VS Code's code command, and procps (pgrep).
Missing native engines are built sequentially with Cargo and a C toolchain.
Native engines live in rust_engines/linux/RemusN/remusN (N = 5 through 8).
Windows executables are not used. No games are started.
HELP
}

[[ ! -L ${BASH_SOURCE[0]} ]] || fail 'Run the actual setup script, not a symbolic link.'
script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
workshop_root=$(cd -- "$script_dir/../.." && pwd -P)
[[ $script_dir == "$workshop_root/utils/linux" ]] || fail 'The utils/linux folder must not be a symbolic link.'

parse_install_options() {
    dry_run=false
    lucas_dir=$HOME/LucasChessR
    lucas_config_dir=
    code_arguments=()
    while (($#)); do
        case "$1" in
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

# Any arguments here are paths reserved for classroom cleanup.
install_remus() {
    local command path cleanup number
    local -a launchers
    [[ $(uname -s) == Linux && $(uname -m) == x86_64 ]] || fail 'Run setup on x86-64 Linux.'
    ((EUID != 0)) || fail 'Run installation as your regular user, without sudo.'
    for command in uv code pgrep; do
        command -v "$command" >/dev/null || fail "Required command is missing from PATH: $command"
    done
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
    bash "$script_dir/install_vscode_extensions.sh" "${code_arguments[@]}"
    uv sync
    [[ -x $workshop_root/.venv/bin/python ]] || fail 'uv sync did not create .venv/bin/python.'
    bash "$script_dir/build_linux_engines.sh" --missing-only
    for number in 1 2 3 4; do
        launchers=("$workshop_root/Day $number - "*/Remus"$number/remus$number.sh")
        ((${#launchers[@]} == 1)) && [[ -f ${launchers[0]} && ! -L ${launchers[0]} ]] || fail "Missing or ambiguous Remus$number launcher."
        chmod +x -- "${launchers[0]}"
    done
    assert_lucas_closed
    "$workshop_root/.venv/bin/python" "$script_dir/install_lucas_engines.py" --lucas-dir "$lucas_dir" --config-dir "$lucas_config_dir"
    printf '%s\n' 'Remus installation complete. Check External engines in Lucas Chess.'
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    parse_install_options "$@"
    if $dry_run; then
        printf '%s\n' "Preview: install VS Code extensions, run uv sync, prepare Linux engines and register Remus1 through Remus8 in $lucas_dir."
        exit 0
    fi
    install_remus
fi
