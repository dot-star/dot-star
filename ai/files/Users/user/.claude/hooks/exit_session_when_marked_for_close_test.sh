#!/usr/bin/env bash

# Check that the hook signals its claude ancestor and touches claude_run's
# close-requested marker only when the session carries a prune or close mark,
# leaving the Space and deleting the mark only for a close mark. Check that a
# pruned close stranding commits on a pull-request-only branch blocks instead,
# unless its mark forces the close.
#
# Run: bash ai/files/Users/user/.claude/hooks/exit_session_when_marked_for_close_test.sh

HOOK="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/exit_session_when_marked_for_close.sh"

SANDBOX="$(cd "$(mktemp -d)" && pwd -P)"
SESSION_ID="test-exit-session-$$"
MARK="/tmp/claude/prune_marks/${SESSION_ID}"
CLOSE_MARK="/tmp/claude/close_marks/${SESSION_ID}"
OPEN_TURN="/tmp/claude/open_turns/${SESSION_ID}"

# Carry a non-ASCII character, so the bash and Python fingerprints must agree on encoding.
LAST_MESSAGE="Pick a subject: 1. Fix foo ✓"
export CLAUDE_RUN_CLOSE_REQUESTED_MARKER="${SANDBOX}/close_requested"

# Skip the hook's wait for sibling Stop hooks, so the stand-in claude only
# has to outlive the kill itself. Each case writes any block before it runs.
export EXIT_SESSION_CLOSE_DELAY_SECONDS=0

# Stub the Space hop under a sandboxed HOME, so a run records any hop instead
# of moving the real screen.
HOP_RECORD="${SANDBOX}/hopped"
export HOME="${SANDBOX}/home"
mkdir --parents "${HOME}/.dot-star/ai/claude"
printf '#!/usr/bin/env bash\ntouch -- "%s"\n' "${HOP_RECORD}" >"${HOME}/.dot-star/ai/claude/follow_closed_full_screen_space.sh"
chmod +x "${HOME}/.dot-star/ai/claude/follow_closed_full_screen_space.sh"

# Read the state folder after HOME moves to the sandbox, the same way the hooks do.
source "$(dirname -- "${BASH_SOURCE[0]}")/claude_state_dir.inc.sh"
mkdir --parents "${claude_state_dir}"
STATE="${claude_state_dir}/${SESSION_ID}.state"
STOP_BLOCKED="${claude_state_dir}/${SESSION_ID}.stop_blocked"

# Stand in for claude with a bash reached through a link named after it, so
# the hook's walk stops there instead of at the claude running this test.
FAKE_CLAUDE="${SANDBOX}/claude"
ln -s /bin/bash "${FAKE_CLAUDE}"

# Abort before any kill when the stand-in doesn't read as claude, since the
# walk would go on to signal the real one. Trail a `true` so bash doesn't exec
# into `ps` and report its name.
fake_comm="$("${FAKE_CLAUDE}" -c 'ps -o comm= -p $$; true')"
if [[ "${fake_comm##*/}" != "claude" ]]; then
    echo "fail: stand-in claude reads as ${fake_comm}"
    rm -r -- "${SANDBOX}"
    exit 1
fi

# Give the close a dirty repo and a transcript ending on a reply that still
# waits on the user, the shape of a close that fired mid-task.
REPO="${SANDBOX}/repo"
git init --quiet "${REPO}"

# Hold a worktree one commit ahead of the main checkout's branch, touched only
# through the transcript, the shape of a close that strands unlanded work.
git -C "${REPO}" \
    -c user.name="test" \
    -c user.email="test@example.com" \
    commit \
    --quiet \
    --allow-empty \
    --message="init"
HELD_WORKTREE="${SANDBOX}/elsewhere/.claude/worktrees/held"
git -C "${REPO}" worktree add --quiet -b "held" "${HELD_WORKTREE}"
git -C "${HELD_WORKTREE}" \
    -c user.name="test" \
    -c user.email="test@example.com" \
    commit \
    --quiet \
    --allow-empty \
    --message="unlanded"

touch -- "${REPO}/staged.txt"
git -C "${REPO}" add -- "staged.txt"
TRANSCRIPT="${SANDBOX}/transcript.jsonl"
{
    jq --null-input --compact-output '{type: "user", message: {content: "x"}}'
    jq --null-input --compact-output --arg command "git -C ${HELD_WORKTREE} status" '{type: "assistant", message: {content: [{type: "tool_use", input: {command: $command}}]}}'
    jq --null-input --compact-output '{type: "assistant", message: {content: [{type: "text", text: "Pick a subject: 1. Fix foo"}]}}'
} >"${TRANSCRIPT}"
CLOSE_LOG="${HOME}/.claude/session_close.jsonl"

failures=0

assert_exit() {
    # Run the hook under the stand-in claude, which outlives the hook's delayed
    # kill unless signaled, and compare "<exit status>, <marker state>, <hop>"
    # against <expected>.
    local label="$1"
    local expected="$2"

    rm --force -- "${CLAUDE_RUN_CLOSE_REQUESTED_MARKER}" "${HOP_RECORD}"

    local input
    input="$(jq \
        --null-input \
        --compact-output \
        --arg sid "${SESSION_ID}" \
        --arg cwd "${REPO}" \
        --arg transcript "${TRANSCRIPT}" \
        --arg message "${LAST_MESSAGE}" \
        '{session_id: $sid, hook_event_name: "Stop", cwd: $cwd, transcript_path: $transcript, last_assistant_message: $message}')"

    # Silence bash's "Terminated" notice for the signaled case.
    {
        "${FAKE_CLAUDE}" -c 'bash "$1" <<<"$2"; sleep 1' _ "${HOOK}" "${input}"
    } 2>/dev/null
    local status=$?

    local marker_state="close not requested"
    if [[ -e "${CLAUDE_RUN_CLOSE_REQUESTED_MARKER}" ]]; then
        marker_state="close requested"
    fi

    local hop_state="stayed"
    if [[ -e "${HOP_RECORD}" ]]; then
        hop_state="hopped"
    fi

    local actual="exit ${status}, ${marker_state}, ${hop_state}"
    if [[ "${actual}" == "${expected}" ]]; then
        echo "✓ ${label}"
    else
        echo "✗ ${label}"
        echo "    expected: ${expected}"
        echo "    actual:   ${actual}"
        failures=$((failures + 1))
    fi
}

# Load describe_turn under the sandboxed HOME, so the include's close log stays in the sandbox.
source "$(dirname -- "${HOOK}")/exit_session.inc.sh"

assert_turn() {
    # Compare the turn describe_turn reads after the stop against <expected>.
    local label="$1"
    local expected="$2"

    local actual
    actual="$(describe_turn "${SESSION_ID}")"
    if [[ "${actual}" == "${expected}" ]]; then
        echo "✓ ${label}"
    else
        echo "✗ ${label}"
        echo "    expected: ${expected}"
        echo "    actual:   ${actual}"
        failures=$((failures + 1))
    fi
}

rm --force -- "${MARK}" "${STOP_BLOCKED}"
mkdir --parents -- "$(dirname -- "${OPEN_TURN}")"
touch -- "${OPEN_TURN}"
assert_exit "unmarked session keeps running" \
    "exit 0, close not requested, stayed"
assert_turn "stop closes the open turn" "closed"

# Record a block the way a blocking Stop hook does through announce_window_state.py.
python_fingerprint="$(python3 -c '
import sys
sys.path.insert(0, sys.argv[1])
from announce_window_state_records import stop_fingerprint
print(stop_fingerprint({"last_assistant_message": sys.argv[2]}), end="")
' "$(dirname -- "${HOOK}")" "${LAST_MESSAGE}")"
printf '%s' "${python_fingerprint}" >"${STOP_BLOCKED}"
assert_turn "stop a sibling hook blocked keeps the turn running" "blocked"

mkdir --parents "$(dirname -- "${MARK}")"
touch -- "${MARK}"
assert_exit "marked session a sibling hook blocked keeps running" \
    "exit 0, close not requested, stayed"

if [[ -e "${MARK}" ]]; then
    echo "✓ blocked stop keeps the mark for the stop that ends the turn"
else
    echo "✗ blocked stop keeps the mark for the stop that ends the turn"
    failures=$((failures + 1))
fi

rm --force -- "${STOP_BLOCKED}"
: >"${OPEN_TURN}"
mkdir --parents -- "$(dirname -- "${STATE}")"
printf '%s' "busy" >"${STATE}"
assert_exit "marked session gets SIGTERM after asking claude_run to close" \
    "exit 143, close requested, stayed"

# Expect one entry, from the marked run only, carrying the evidence a
# premature close leaves behind.
expected_entry="1 stop hook | open busy | A  staged.txt | ${HELD_WORKTREE} 1 | x | Pick a subject: 1. Fix foo"
actual_entry="$(jq \
    --slurp \
    --raw-output \
    '"\(length) \(.[0].trigger) | \(.[0].turn) \(.[0].state) | \(.[0].uncommitted | join(",")) | \(.[0].held_worktrees | map("\(.path) \(.ahead)") | join(",")) | \(.[0].last_prompt) | \(.[0].last_reply_tail)"' \
    "${CLOSE_LOG}" 2>&1)"
if [[ "${actual_entry}" == "${expected_entry}" ]]; then
    echo "✓ close log records trigger, turn, state, dirty tree, held worktree and last exchange"
else
    echo "✗ close log records trigger, turn, state, dirty tree, held worktree and last exchange"
    echo "    expected: ${expected_entry}"
    echo "    actual:   ${actual_entry}"
    failures=$((failures + 1))
fi

rm --force -- "${MARK}" "${STOP_BLOCKED}"
mkdir --parents "$(dirname -- "${CLOSE_MARK}")"
touch -- "${CLOSE_MARK}"
: >"${OPEN_TURN}"
assert_exit "close-marked session leaves its Space and gets SIGTERM" \
    "exit 143, close requested, hopped"

if [[ ! -e "${CLOSE_MARK}" ]]; then
    echo "✓ close deletes the close mark, so a resumed session stays open"
else
    echo "✗ close deletes the close mark, so a resumed session stays open"
    failures=$((failures + 1))
fi

# Build a main checkout one commit ahead of a remote whose path reads as
# GitHub, and stub `gh` to answer whether that branch takes only pull requests.
SHIP_REMOTE="${SANDBOX}/github.com/owner/name.git"
SHIP_REPO="${SANDBOX}/ship"
git init --quiet --bare "${SHIP_REMOTE}"
git clone --quiet "${SHIP_REMOTE}" "${SHIP_REPO}" 2>/dev/null
for message in "shipped" "unshipped"; do
    git -C "${SHIP_REPO}" \
        -c user.name="test" \
        -c user.email="test@example.com" \
        commit \
        --quiet \
        --allow-empty \
        --message="${message}"
    if [[ "${message}" == "shipped" ]]; then
        git -C "${SHIP_REPO}" push --quiet --set-upstream "origin" "HEAD" 2>/dev/null
    fi
done

mkdir --parents "${SANDBOX}/bin"
printf '#!/usr/bin/env bash\nif [[ "$2" == "repos/owner/name/rules/branches/"* ]]; then\n    echo "${GH_STUB_REQUIRES_PR}"\nelse\n    exit 1\nfi\n' >"${SANDBOX}/bin/gh"
chmod +x "${SANDBOX}/bin/gh"
export PATH="${SANDBOX}/bin:${PATH}"

assert_ship_check() {
    # Stop a session in the ship repo whose prune mark holds <mark_content>,
    # with `gh` answering <requires_pr>, and compare "<exit status>,
    # <decision>, <mark>" against <expected>.
    local label="$1"
    local mark_content="$2"
    local requires_pr="$3"
    local expected="$4"

    rm --force -- "${STOP_BLOCKED}"
    : >"${OPEN_TURN}"
    printf '%s' "${mark_content}" >"${MARK}"

    local input
    input="$(jq \
        --null-input \
        --compact-output \
        --arg sid "${SESSION_ID}" \
        --arg cwd "${SHIP_REPO}" \
        --arg message "${LAST_MESSAGE}" \
        '{session_id: $sid, hook_event_name: "Stop", cwd: $cwd, transcript_path: "", last_assistant_message: $message}')"

    local output
    output="$(
        GH_STUB_REQUIRES_PR="${requires_pr}" \
            "${FAKE_CLAUDE}" -c 'bash "$1" <<<"$2"; sleep 1' _ "${HOOK}" "${input}" 2>/dev/null
    )"
    local status=$?

    local decision="none"
    if [[ -n "${output}" ]]; then
        decision="$(jq --raw-output '.decision' <<<"${output}")"
    fi

    local mark_state="unmarked"
    if [[ -e "${MARK}" ]]; then
        mark_state="marked"
    fi

    local actual="exit ${status}, ${decision}, ${mark_state}"
    if [[ "${actual}" == "${expected}" ]]; then
        echo "✓ ${label}"
    else
        echo "✗ ${label}"
        echo "    expected: ${expected}"
        echo "    actual:   ${actual}"
        failures=$((failures + 1))
    fi
}

assert_ship_check "close stranding commits on a pull-request-only branch blocks and drops the mark" \
    "" "true" "exit 0, block, unmarked"
assert_ship_check "forced close stranding commits on a pull-request-only branch goes through" \
    "force" "true" "exit 143, none, marked"
assert_ship_check "close ahead of a branch taking direct pushes goes through" \
    "" "false" "exit 143, none, marked"
git -C "${SHIP_REPO}" push --quiet "origin" "HEAD:refs/heads/pr" 2>/dev/null
assert_ship_check "close after the commits reach a remote branch goes through" \
    "" "true" "exit 143, none, marked"

rm --force -- "${MARK}" "${CLOSE_MARK}" "${OPEN_TURN}" "${STATE}" "${STOP_BLOCKED}"
rm -r -- "${SANDBOX}"

if [[ "${failures}" -eq 0 ]]; then
    echo "pass"
else
    echo "fail: ${failures}"
    exit 1
fi
