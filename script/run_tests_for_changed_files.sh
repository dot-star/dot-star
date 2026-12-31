#!/usr/bin/env bash
#
# Run every test suite in the repo that the given changed files touch, so a
# new `*_test.sh` or `*_test.py` runs on commit without a pre-commit entry of
# its own.
#
# A suite is a `<subject>_test.sh` or `<subject>_test.py` file the repo tracks
# or would track. A changed file selects a suite when either:
#   - it sits in the suite's folder and its name starts with the subject (the
#     subject itself, its test, its test cases)
#   - the suite or its subject names it as a word: its file name (a sourced
#     script, a test cases file), or for a Python file its bare module name
# A change to this script or to the test wrapper selects every suite.
#
# Run each suite through script/run_test_like_ci.sh, which clears the git
# variables a commit hook inherits and gives the suite its own empty HOME.
#
# Usage:
#     script/run_tests_for_changed_files.sh <changed_file> [<changed_file> ...]
#     script/run_tests_for_changed_files.sh --list <changed_file> [<changed_file> ...]
#
# --list prints the selected suites, one per line, without running them.

set -euo pipefail

runner_path="script/run_tests_for_changed_files.sh"
wrapper_path="script/run_test_like_ci.sh"

# Print the folder holding the given path, "." for a bare file name. String
# operations rather than dirname keep the per-suite loops free of forks.
folder_of() {
    local path="$1"

    if [[ "${path}" == *"/"* ]]; then
        printf '%s' "${path%/*}"
    else
        printf '%s' "."
    fi
}

# Report whether any changed file belongs to the given suite, by path or by
# the suite naming it. The header above lists both rules.
suite_selected() {
    local test_file="$1"
    local test_dir="$2"
    local subject="$3"
    local index
    local subject_file
    local subject_files=()

    for index in "${!changed_files[@]}"; do
        if [[ "${changed_files[index]}" == "${runner_path}" ]]; then
            return 0
        elif [[ "${changed_files[index]}" == "${wrapper_path}" ]]; then
            return 0
        elif [[ "${changed_dirs[index]}" == "${test_dir}" && "${changed_names[index]}" == "${subject}."* ]]; then
            return 0
        elif [[ "${changed_dirs[index]}" == "${test_dir}" && "${changed_names[index]}" == "${subject}_"* ]]; then
            return 0
        fi
    done

    for subject_file in "${test_file}" "${test_dir}/${subject}".*; do
        if [[ -f "${subject_file}" ]]; then
            subject_files+=("${subject_file}")
        fi
    done

    command grep \
        --fixed-strings \
        --file="${changed_words_file}" \
        --no-messages \
        --quiet \
        --word-regexp \
        -- \
        "${subject_files[@]}"
}

list_only=false
if [[ "${1:-}" == "--list" ]]; then
    list_only=true
    shift
fi

if [[ "$#" -eq 0 ]]; then
    exit 0
fi

changed_files=("$@")
changed_dirs=()
changed_names=()
failed_suites=()
selected_suites=()
log_dir="$(mktemp -d)"

# Split each changed file into folder and name once, and collect the words a
# suite names it by, so one grep per suite checks them all.
changed_words_file="$(mktemp)"
trap 'rm -rf -- "${changed_words_file}" "${log_dir}"' EXIT
for changed_file in "${changed_files[@]}"; do
    changed_name="${changed_file##*/}"
    changed_dirs+=("$(folder_of "${changed_file}")")
    changed_names+=("${changed_name}")
    echo "${changed_name}" >>"${changed_words_file}"
    if [[ "${changed_name}" == *".py" ]]; then
        echo "${changed_name%.py}" >>"${changed_words_file}"
    fi
done

# List every suite file, tracked or untracked but not ignored, so a suite
# staged in this commit counts while ignored worktree copies stay out.
while IFS= read -r -d '' test_file; do
    test_dir="$(folder_of "${test_file}")"
    subject="${test_file##*/}"
    subject="${subject%_test.*}"

    if ! suite_selected "${test_file}" "${test_dir}" "${subject}"; then
        continue
    elif [[ "${list_only}" == "true" ]]; then
        echo "${test_file}"
        continue
    fi

    selected_suites+=("${test_file}")
done < <(
    git ls-files \
        -z \
        --cached \
        --others \
        --exclude-standard \
        -- \
        "*_test.sh" \
        "*_test.py" |
        sort --zero-terminated --unique
)

# Run the suite at the given index and path, logging its output and exit
# status to their own files. Always succeed, so xargs keeps starting suites.
run_suite() {
    local index="$1"
    local test_file="$2"
    local interpreter
    local suite_status

    if [[ "${test_file}" == *".py" ]]; then
        interpreter="python3"
    else
        interpreter="bash"
    fi

    if bash "${wrapper_path}" "${interpreter}" "${test_file}" </dev/null >"${log_dir}/${index}.log" 2>&1; then
        suite_status=0
    else
        suite_status=$?
    fi
    echo "${suite_status}" >"${log_dir}/${index}.status"
}
export -f run_suite
export wrapper_path
export log_dir

# Run up to one suite per CPU at once through xargs rather than `&` jobs,
# which bash starts with SIGINT ignored, so a suite that tests Ctrl+C sees it.
max_jobs="$(getconf _NPROCESSORS_ONLN)"

# Yield the CPU to interactive work, so a shell opened mid-commit still starts fast.
low_priority=()
if command -v taskpolicy >/dev/null; then
    low_priority=(taskpolicy -c "utility")
fi

for ((index = 0; index < ${#selected_suites[@]}; index++)); do
    printf '%s\0%s\0' "${index}" "${selected_suites[index]}"
done |
    ${low_priority[@]+"${low_priority[@]}"} xargs \
        -0 \
        -n 2 \
        -r \
        -P "${max_jobs}" \
        bash -c 'run_suite "$1" "$2"' "_"

# Print each suite's log whole, in suite order, so the report reads the same
# however the runs interleaved.
for ((index = 0; index < ${#selected_suites[@]}; index++)); do
    echo "== ${selected_suites[index]} =="
    cat -- "${log_dir}/${index}.log"
    if [[ "$(<"${log_dir}/${index}.status")" != "0" ]]; then
        failed_suites+=("${selected_suites[index]}")
    fi
done

if [[ "${#failed_suites[@]}" -gt 0 ]]; then
    echo ""
    echo "Failed suites:"
    printf '  %s\n' "${failed_suites[@]}"
    exit 1
fi
