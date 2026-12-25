#!/usr/bin/env bash
# Destructive classroom setup. Use --dry-run to preview the files it removes.
set -euo pipefail
shopt -s nullglob dotglob

[[ ! -L ${BASH_SOURCE[0]} ]] || { echo 'Run the actual setup script, not a symbolic link.' >&2; exit 1; }
script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
[[ ! -L $script_dir/install.sh ]] || { echo 'Refusing a linked installer.' >&2; exit 1; }
source "$script_dir/install.sh"
parse_install_options "$@"

# Resolve every cleanup target and reject links in any ancestor or descendant.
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

for required in pyproject.toml uv.lock .python-version Remus.code-workspace utils/linux/install_vscode_extensions.sh utils/linux/install_lucas_engines.py utils/linux/build_linux_engines.sh; do
    check_child "$required"
    [[ -f $workshop_root/$required ]] || fail "Not a complete workshop clone: missing $required"
done
setup_scripts=("$script_dir/setup_student.sh")
check_child utils/linux/setup_student.sh
check_child utils/setup_student.ps1
if [[ -f $workshop_root/utils/setup_student.ps1 ]]; then
    setup_scripts=("$workshop_root/utils/setup_student.ps1" "${setup_scripts[@]}")
fi
check_child .workshop-student.json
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
    printf '%s\n' 'Preview: run install.sh, then remove the following files and folders.'
    for path in "${cleanup_paths[@]}" "${setup_scripts[@]}"; do
        printf 'Would remove: %s\n' "$path"
    done
    exit 0
fi

install_remus "${cleanup_paths[@]}"

# Check the entire removal list again before the first deletion.
for path in "${cleanup_paths[@]}" "${setup_scripts[@]}" "$workshop_root/.workshop-student.json"; do
    check_child "${path#"$workshop_root/"}"
done
for path in "${cleanup_paths[@]}"; do
    rm -rf -- "$path"
done
printf '%s\n' '{"prepared": true, "layout": 1}' > "$workshop_root/.workshop-student.json"
rm -- "${setup_scripts[@]}"
printf '%s\n' 'Workshop setup complete. Remus1 through Remus8 are registered in Lucas Chess. Python folders retain guides, verifiers, launchers, and supplied data. Type the engine modules from the period screenshots.'
