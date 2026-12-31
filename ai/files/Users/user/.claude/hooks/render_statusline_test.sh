#!/usr/bin/env bash
# Tests for render_statusline.sh.
# Feeds the bar a synthetic statusLine payload and asserts how the session
# segment at its end reads with and without a terminal.
#
# Run: bash ai/files/Users/user/.claude/hooks/render_statusline_test.sh

set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STATUSLINE="${SCRIPT_DIR}/render_statusline.sh"

fixture_home="$(mktemp -d)"
trap 'rm -r "${fixture_home}"' EXIT

# Stand in for ps, since the suite runs under neither claude nor a terminal.
mkdir "${fixture_home}/bin"
cat >"${fixture_home}/bin/ps" <<'PS'
#!/usr/bin/env bash
case "$*" in
"-o comm= -p "*)
    echo "claude"
    ;;
"-o tty= -p "*)
    echo "${FIXTURE_TTY}"
    ;;
*)
    exit 1
    ;;
esac
PS
chmod +x "${fixture_home}/bin/ps"

export HOME="${fixture_home}"
export PATH="${fixture_home}/bin:${PATH}"

passes=0
fails=0

# Report one run by whether the bar ends with the expected session segment.
run_test() {
    local label="$1"
    local tty_name="$2"
    local session_id="$3"
    local expected_end="$4"
    local bar

    bar="$(
        command jq \
            --null-input \
            --arg session_id "${session_id}" \
            '{session_id: $session_id, cwd: "/", transcript_path: ""}' |
            FIXTURE_TTY="${tty_name}" "${STATUSLINE}"
    )"

    if [[ "${bar}" == *"${expected_end}"$'\033[0m' ]]; then
        passes=$((passes + 1))
        printf "  PASS  %s\n" "${label}"
    else
        fails=$((fails + 1))
        printf "  FAIL  %s: missing %s in %s\n" "${label}" "${expected_end}" "${bar}"
    fi
}

echo "== Session segment =="
run_test "terminal name leads the id" "ttys003 " "12345678-90ab-cdef-1234-567890abcdef" "[ttys003 1234567]"
run_test "id alone without a terminal" "??" "12345678-90ab-cdef-1234-567890abcdef" "[1234567]"
run_test "terminal name alone without an id" "ttys003 " "" "[ttys003]"

echo ""
echo "== Summary: ${passes} passed, ${fails} failed =="

if [[ "${fails}" -gt 0 ]]; then
    exit 1
fi
