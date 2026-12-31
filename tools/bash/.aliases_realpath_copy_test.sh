#!/usr/bin/env bash
# Tests for realpath_copy_to_clipboard (`rc`) in .aliases.sh: which paths reach the clipboard and which are refused.
#
# Runs each case in bash and, when installed, zsh, with the clipboard command replaced by a write to a file.
#
# Run: bash tools/bash/.aliases_realpath_copy_test.sh

set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export ALIASES="${SCRIPT_DIR}/.aliases.sh"

# Resolve the temp dir, since macOS keeps it behind a symlink.
work="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "${work}"' EXIT

export CLIPBOARD="${work}/clipboard"
export WORK="${work}"

touch "${work}/foo.txt"
touch "${work}/two words.txt"

cat >"${work}/run.sh" <<'EOF'
if [[ -n "${BASH_VERSION:-}" ]]; then
    shopt -s expand_aliases
fi

source "${ALIASES}" >/dev/null 2>&1

conditional_c() {
    cat >"${CLIPBOARD}"
}

cd "${WORK}" || exit 2
realpath_copy_to_clipboard "${@}"
EOF

passes=0
fails=0

check() {
    local label="${1}"
    local actual="${2}"
    local expected="${3}"

    if [[ "${actual}" == "${expected}" ]]; then
        passes=$((passes + 1))
        printf "  PASS  %s\n" "${label}"
    else
        fails=$((fails + 1))
        printf "  FAIL  %s\n" "${label}"
        diff <(echo "${expected}") <(echo "${actual}")
    fi
}

# Run rc over the given paths, leaving its exit code, clipboard and stderr in globals.
run_rc() {
    local shell_name="${1}"
    shift

    printf "untouched" >"${CLIPBOARD}"
    "${shell_name}" "${work}/run.sh" "${@}" 2>"${work}/stderr"
    exit_code="${?}"
    clipboard="$(cat "${CLIPBOARD}")"
    errors="$(cat "${work}/stderr")"
}

both_paths="\"${work}/foo.txt\""
both_paths+=$'\n'"\"${work}/two words.txt\""

for shell_name in "bash" "zsh"; do
    if ! command -v "${shell_name}" >/dev/null; then
        printf "  SKIP  %s is not installed\n" "${shell_name}"
        continue
    fi

    run_rc "${shell_name}" "foo.txt" "two words.txt"
    check "${shell_name}: existing paths exit 0" "${exit_code}" "0"
    check "${shell_name}: existing paths are copied" "${clipboard}" "${both_paths}"

    run_rc "${shell_name}" "foo."
    error_lines_naming_path="$(grep --count --fixed-strings "foo." <<<"${errors}")"
    check "${shell_name}: missing file exits 1" "${exit_code}" "1"
    check "${shell_name}: missing file leaves clipboard alone" "${clipboard}" "untouched"
    check "${shell_name}: missing file is named in the error" "${error_lines_naming_path}" "1"

    run_rc "${shell_name}" "nope/foo.txt"
    check "${shell_name}: missing folder exits 1" "${exit_code}" "1"
    check "${shell_name}: missing folder leaves clipboard alone" "${clipboard}" "untouched"

    run_rc "${shell_name}" "foo.txt" "bar.txt"
    check "${shell_name}: one missing path exits 1" "${exit_code}" "1"
    check "${shell_name}: one missing path copies nothing" "${clipboard}" "untouched"
done

printf "\n%d passed, %d failed\n" "${passes}" "${fails}"
[[ "${fails}" -eq 0 ]]
