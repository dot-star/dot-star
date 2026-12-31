#!/usr/bin/env bash
# Exercise pretty_cat and pretty_head end to end: run each under a pseudo-terminal
# with stub `bat' and `glow' on PATH and assert which command each call reaches with which
# arguments, plus the plain fallback when output goes into a pipe.
# Usage:
#   $ bash tools/bat/.aliases_pretty_print_test.sh [<checkout to test>]

set -euo pipefail

# Default to the checkout this script lives in.
checkout="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
bat_aliases="${checkout}/tools/bat/.aliases.sh"

work_dir="$(command mktemp -d)"
trap 'rm -rf "${work_dir}"' EXIT

# Stand in for `bat' so the test pins the arguments it gets and needs no real install.
mkdir "${work_dir}/bin"
cat >"${work_dir}/bin/bat" <<'EOF'
#!/usr/bin/env bash
echo "bat ${*}"
EOF
chmod +x "${work_dir}/bin/bat"

# Stand in for `glow' too, plus `tput' so the width it gets is fixed.
cat >"${work_dir}/bin/glow" <<'EOF'
#!/usr/bin/env bash
echo "PAGER=${PAGER} glow ${*}"
if read -r -t 1 line; then
    echo "glow read stdin: ${line}"
fi
EOF
chmod +x "${work_dir}/bin/glow"
cat >"${work_dir}/bin/tput" <<'EOF'
#!/usr/bin/env bash
echo "100"
EOF
chmod +x "${work_dir}/bin/tput"

# End the session on end of output by raising: the pty module in macOS's own Python otherwise waits forever.
cat >"${work_dir}/run_in_pty.py" <<'EOF'
import os
import pty
import sys


def read_output(fd: int) -> bytes:
    output = os.read(fd, 1024)
    if not output:
        raise OSError("end of output")
    return output


pty.spawn(sys.argv[1:], master_read=read_output)
EOF

printf 'one\ntwo\nthree\n' >"${work_dir}/a.txt"
printf 'four\nfive\n' >"${work_dir}/b.txt"
printf '# six\n' >"${work_dir}/c.md"

# Run a command under a pseudo-terminal, so `[[ -t 1 ]]' holds inside the wrapper.
run_in_tty() {
    local shell="${1}"
    local command="${2}"

    (
        cd "${work_dir}"
        PATH="${work_dir}/bin:${PATH}" python3 \
            "${work_dir}/run_in_pty.py" \
            "${shell}" \
            -c "source '${bat_aliases}'; ${command}" \
            </dev/null
    ) |
        tr -d '\r'
}

# Run a command with its output going into a pipe, as a script would.
run_in_pipe() {
    local shell="${1}"
    local command="${2}"

    (
        cd "${work_dir}"
        PATH="${work_dir}/bin:${PATH}" "${shell}" \
            -c "source '${bat_aliases}'; ${command} | command cat"
    )
}

failures=0

check() {
    local shell="${1}"
    local runner="${2}"
    local command="${3}"
    local expected="${4}"
    local actual

    actual="$("${runner}" "${shell}" "${command}")"

    if [[ "${actual}" == "${expected}" ]]; then
        echo "✓ ${shell}: ${command}"
    else
        echo "✗ ${shell}: ${command}"
        echo "  wanted:"
        echo "${expected}" | sed 's/^/    /'
        echo "  got:"
        echo "${actual}" | sed 's/^/    /'
        failures=$((failures + 1))
    fi
}

two_file_banner="==> a.txt <=="
two_file_banner+=$'\nbat --line-range=:3 --paging=never --style=plain a.txt'
two_file_banner+=$'\n'
two_file_banner+=$'\n==> b.txt <=='
two_file_banner+=$'\nbat --line-range=:3 --paging=never --style=plain b.txt'

# Expect what plain head itself prints for a zero count: macOS's refuses it where GNU's prints nothing.
plain_head_zero_lines="$(command head -n 0 "${work_dir}/a.txt" 2>&1 || true)"

# Test zsh too where it's installed, since both shells source the aliases.
shells=("bash")
if command -v "zsh" &>/dev/null; then
    shells+=("zsh")
fi

for shell in "${shells[@]}"; do
    check "${shell}" "run_in_tty" "pretty_cat a.txt" "bat --style=plain a.txt"
    check "${shell}" "run_in_tty" "pretty_cat -n a.txt" "bat --style=plain -n a.txt"
    check "${shell}" "run_in_tty" "pretty_cat -v a.txt" $'one\ntwo\nthree'
    check "${shell}" "run_in_pipe" "pretty_cat a.txt" $'one\ntwo\nthree'

    check "${shell}" "run_in_tty" "pretty_cat c.md" "PAGER=less --RAW-CONTROL-CHARS --quit-if-one-screen glow --pager --style=${checkout}/tools/glow/style.json --width=100 c.md"
    check "${shell}" "run_in_tty" "echo x | pretty_cat c.md" "PAGER=less --RAW-CONTROL-CHARS --quit-if-one-screen glow --pager --style=${checkout}/tools/glow/style.json --width=100 c.md"
    check "${shell}" "run_in_tty" "pretty_cat -n c.md" "bat --style=plain -n c.md"
    check "${shell}" "run_in_tty" "pretty_cat a.txt c.md" "bat --style=plain a.txt c.md"
    check "${shell}" "run_in_pipe" "pretty_cat c.md" "# six"

    check "${shell}" "run_in_tty" "pretty_head a.txt" "bat --line-range=:10 --paging=never --style=plain a.txt"
    check "${shell}" "run_in_tty" "pretty_head -n 2 a.txt" "bat --line-range=:2 --paging=never --style=plain a.txt"
    check "${shell}" "run_in_tty" "pretty_head -n2 a.txt" "bat --line-range=:2 --paging=never --style=plain a.txt"
    check "${shell}" "run_in_tty" "pretty_head -2 a.txt" "bat --line-range=:2 --paging=never --style=plain a.txt"
    check "${shell}" "run_in_tty" "pretty_head --lines=2 a.txt" "bat --line-range=:2 --paging=never --style=plain a.txt"
    check "${shell}" "run_in_tty" "pretty_head --lines 2 a.txt" "bat --line-range=:2 --paging=never --style=plain a.txt"
    check "${shell}" "run_in_tty" "pretty_head -n 3 a.txt b.txt" "${two_file_banner}"
    check "${shell}" "run_in_tty" "pretty_head -c 3 a.txt" "one"
    check "${shell}" "run_in_tty" "pretty_head -n 0 a.txt" "${plain_head_zero_lines}"
    check "${shell}" "run_in_tty" "printf 'x\ny\n' | pretty_head -n 1" "x"
    check "${shell}" "run_in_pipe" "pretty_head -n 1 a.txt" "one"
done

echo

if [[ "${failures}" -gt 0 ]]; then
    echo "${failures} check(s) failed"
    exit 1
fi

echo "All checks passed"
