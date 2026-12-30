#!/usr/bin/env bash
#
# Test which audits run_zizmor_like_ci.sh runs, with stub `gh` and `zizmor` commands.
#
# Run: bash script/run_zizmor_like_ci_test.sh

set -u

script_path="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/run_zizmor_like_ci.sh"
stub_dir="$(mktemp -d)"
trap 'rm -rf -- "${stub_dir}"' EXIT
fails=0

# Print the token, or fail the way a logged-out `gh` does when there is none.
cat >"${stub_dir}/gh" <<'STUB'
#!/usr/bin/env bash
if [[ -z "${STUB_GH_TOKEN}" ]]; then
    exit 1
fi
echo "${STUB_GH_TOKEN}"
STUB

# Log each call, then exit with the online status unless told to stay offline.
cat >"${stub_dir}/zizmor" <<'STUB'
#!/usr/bin/env bash
echo "token=${GH_TOKEN:-} args=$*" >>"${STUB_LOG}"
if [[ "$1" == "--offline" ]]; then
    exit 0
fi
exit "${STUB_ONLINE_STATUS}"
STUB
chmod +x "${stub_dir}/gh" "${stub_dir}/zizmor"

# Run the script against the stubs and compare its exit status and zizmor calls.
check() {
    local name="$1"
    local env_token="$2"
    local gh_token="$3"
    local online_status="$4"
    local expected_status="$5"
    local expected_calls="$6"
    local actual_status
    local actual_calls

    : >"${stub_dir}/log"
    if env \
        GH_TOKEN="${env_token}" \
        PATH="${stub_dir}:${PATH}" \
        STUB_GH_TOKEN="${gh_token}" \
        STUB_LOG="${stub_dir}/log" \
        STUB_ONLINE_STATUS="${online_status}" \
        bash "${script_path}" "foo" 2>/dev/null; then
        actual_status=0
    else
        actual_status=$?
    fi
    actual_calls="$(<"${stub_dir}/log")"

    if [[ "${actual_status}" == "${expected_status}" && "${actual_calls}" == "${expected_calls}" ]]; then
        echo "ok: ${name}"
    else
        fails=$((fails + 1))
        echo "FAIL: ${name}"
        echo "  expected status ${expected_status}, calls: ${expected_calls}"
        echo "  actual status ${actual_status}, calls: ${actual_calls}"
    fi
}

check "borrows gh token" "" "12345" 0 0 "token=12345 args=foo"
check "keeps token already set" "67890" "12345" 0 0 "token=67890 args=foo"
check "reports online findings" "" "12345" 13 13 "token=12345 args=foo"
check "runs offline without token" "" "" 13 0 "token= args=--offline foo"

retried_calls="token=12345 args=foo"
retried_calls+=$'\ntoken=12345 args=--offline foo'
check "retries offline when online audits break" "" "12345" 1 0 "${retried_calls}"
check "fails on broken online audits when token already set" "67890" "" 1 1 "token=67890 args=foo"

if [[ "${fails}" -gt 0 ]]; then
    exit 1
fi
