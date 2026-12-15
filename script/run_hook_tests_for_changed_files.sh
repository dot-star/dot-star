#!/usr/bin/env bash
#
# Run every Claude Code hook test suite the given changed files touch, so a
# new hook's suite runs on commit without a pre-commit entry of its own.
#
# A changed hook file selects a suite when its name starts with the suite's
# hook name (the hook, its test, its test cases), or when the hook or its test
# names it as a word (a shared include, an imported module). A change to this
# script or to the git-env wrapper selects every suite.
#
# Run it through script/run_test_without_outer_git_env.sh, which clears the
# git variables a commit hook inherits.
#
# Usage: script/run_hook_tests_for_changed_files.sh <changed_file> [<changed_file> ...]

set -euo pipefail

hooks_dir="ai/files/Users/user/.claude/hooks"
runner_path="script/run_hook_tests_for_changed_files.sh"
wrapper_path="script/run_test_without_outer_git_env.sh"

# Report whether the changed file belongs to the suite for the given hook.
suite_covers() {
    local hook_name="$1"
    local changed_file="$2"
    local changed_name
    local changed_stem

    changed_name="$(basename "${changed_file}")"
    changed_stem="${changed_name%%.*}"

    if [[ "${changed_file}" == "${runner_path}" ]]; then
        return 0
    elif [[ "${changed_file}" == "${wrapper_path}" ]]; then
        return 0
    elif [[ "${changed_file}" != "${hooks_dir}/"* ]]; then
        return 1
    elif [[ "${changed_name}" == "${hook_name}."* ]]; then
        return 0
    elif [[ "${changed_name}" == "${hook_name}_"* ]]; then
        return 0
    fi

    command grep \
        --fixed-strings \
        --no-messages \
        --quiet \
        --word-regexp \
        -- "${changed_stem}" \
        "${hooks_dir}/${hook_name}".* \
        "${hooks_dir}/${hook_name}_test".*
}

# Report whether any changed file belongs to the suite for the given hook.
suite_selected() {
    local hook_name="$1"
    local changed_file

    for changed_file in "${changed_files[@]}"; do
        if suite_covers "${hook_name}" "${changed_file}"; then
            return 0
        fi
    done

    return 1
}

if [[ "$#" -eq 0 ]]; then
    exit 0
fi

changed_files=("$@")
failed_suites=()

for test_file in "${hooks_dir}"/*_test.sh "${hooks_dir}"/*_test.py; do
    test_name="$(basename "${test_file}")"
    hook_name="${test_name%_test.*}"

    if ! suite_selected "${hook_name}"; then
        continue
    fi

    if [[ "${test_file}" == *".py" ]]; then
        interpreter="python3"
    else
        interpreter="bash"
    fi

    echo "== ${test_name} =="
    if ! "${interpreter}" "${test_file}" </dev/null; then
        failed_suites+=("${test_name}")
    fi
done

if [[ "${#failed_suites[@]}" -gt 0 ]]; then
    echo ""
    echo "Failed suites:"
    printf '  %s\n' "${failed_suites[@]}"
    exit 1
fi
