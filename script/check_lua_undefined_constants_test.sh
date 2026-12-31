#!/usr/bin/env bash
#
# Test what check_lua_undefined_constants.sh passes, fails and refuses to vouch for.
#
# Run: bash script/check_lua_undefined_constants_test.sh

set -u

script_path="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/check_lua_undefined_constants.sh"
bash_path="$(command -v bash)"
work_dir="$(mktemp -d)"
trap 'rm -rf -- "${work_dir}"' EXIT
fails=0

mkdir "${work_dir}/empty_path"
echo 'FOO = 1; print(FOO)' >"${work_dir}/defined.lua"
echo 'print(FOO)' >"${work_dir}/undefined.lua"
echo 'print(' >"${work_dir}/broken.lua"

# Run the script on the given files under the given PATH and compare its exit status and output.
check() {
    local name="$1"
    local search_path="$2"
    local expected_status="$3"
    local expected_output="$4"
    shift 4
    local actual_status
    local actual_output

    if actual_output="$(cd "${work_dir}" && PATH="${search_path}" "${bash_path}" "${script_path}" "$@" 2>/dev/null)"; then
        actual_status=0
    else
        actual_status=$?
    fi

    if [[ "${actual_status}" == "${expected_status}" && "${actual_output}" == "${expected_output}" ]]; then
        echo "ok: ${name}"
    else
        fails=$((fails + 1))
        echo "FAIL: ${name}"
        echo "  expected: ${expected_status} ${expected_output}"
        echo "  actual:   ${actual_status} ${actual_output}"
    fi
}

check "passes a file that defines its constants" \
    "${PATH}" \
    0 \
    "" \
    "defined.lua"

check "fails a file that reads an undefined constant" \
    "${PATH}" \
    1 \
    "undefined.lua: reads undefined constant FOO" \
    "undefined.lua"

check "fails a file luac can't parse and still checks the next one" \
    "${PATH}" \
    1 \
    "broken.lua: not checked, since luac failed
undefined.lua: reads undefined constant FOO" \
    "broken.lua" \
    "undefined.lua"

check "fails when luac isn't installed" \
    "${work_dir}/empty_path" \
    1 \
    "defined.lua: not checked, since luac failed" \
    "defined.lua"

if [[ "${fails}" -gt 0 ]]; then
    exit 1
fi
