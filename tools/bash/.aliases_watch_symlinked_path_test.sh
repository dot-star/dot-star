#!/usr/bin/env bash
# Tests for alias_watch_file (`wf`) in .aliases.sh: a file reached through a symlinked folder is watched by its real path.
#
# Runs each case in bash and, when installed, zsh, with `watchman-wait` replaced by a script that records its arguments.
#
# Run: bash tools/bash/.aliases_watch_symlinked_path_test.sh

set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export ALIASES="${SCRIPT_DIR}/.aliases.sh"

# Resolve the temp dir, since macOS keeps it behind a symlink.
work="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "${work}"' EXIT

export WATCH_ARGS="${work}/watch_args"
export WORK="${work}"

mkdir "${work}/bin"
mkdir "${work}/cwd"
mkdir "${work}/real"
touch "${work}/real/foo.txt"
ln -s "${work}/real" "${work}/link"

# Record the arguments, then fail so the watch loop ends.
cat >"${work}/bin/watchman-wait" <<'EOF'
#!/usr/bin/env bash
printf "%s\n" "${@}" >"${WATCH_ARGS}"
exit 1
EOF
chmod +x "${work}/bin/watchman-wait"

cat >"${work}/run.sh" <<'EOF'
source "${ALIASES}" >/dev/null 2>&1

require_watchman() {
    :
}

PATH="${WORK}/bin:${PATH}"

# Sit outside the linked folder, so its path stays absolute.
cd "${WORK}/cwd" || exit 2
alias_watch_file "${@}"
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

# Print the arguments `watchman-wait` gets when watching the given file.
watch_args_for() {
    local shell_name="${1}"
    local file="${2}"

    printf "never called" >"${WATCH_ARGS}"
    "${shell_name}" "${work}/run.sh" --quiet "${file}" "true" >/dev/null 2>&1
    cat "${WATCH_ARGS}"
}

expected_args="--max-events=1"
expected_args+=$'\n--pattern'
expected_args+=$'\nfoo.txt'
expected_args+=$'\n--relative'
expected_args+=$'\n'"${work}/real"
expected_args+=$'\n--'
expected_args+=$'\n'"${work}/real"

for shell_name in "bash" "zsh"; do
    if ! command -v "${shell_name}" >/dev/null; then
        printf "  SKIP  %s is not installed\n" "${shell_name}"
        continue
    fi

    actual_args="$(watch_args_for "${shell_name}" "${work}/link/foo.txt")"
    check "${shell_name}: symlinked folder is watched by its real path" "${actual_args}" "${expected_args}"

    # Nest two missing folders, since GNU realpath accepts a path missing only its last part.
    actual_args="$(watch_args_for "${shell_name}" "${work}/nope/nope/foo.txt")"
    check "${shell_name}: missing folder is never watched" "${actual_args}" "never called"
done

printf "\n%d passed, %d failed\n" "${passes}" "${fails}"
[[ "${fails}" -eq 0 ]]
