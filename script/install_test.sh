#!/usr/bin/env bash
# Tests for setup_bootstrap, drop_requires_shadowing_block, ensure_symlink, the run lock in install.sh and the run marker in the top-level install.sh.
#
# Sources just those pieces out of install.sh (the rest of the
# script touches the real home directory) and runs them against fixtures.
#
# Run: bash script/install_test.sh

set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
INSTALL="${SCRIPT_DIR}/install.sh"
SNIPPET='[[ -r ~/.dot-star/bootstrap/.bash_profile ]] && source ~/.dot-star/bootstrap/.bash_profile'

work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT

# Pull the function body out of install.sh.
awk '/^setup_bootstrap\(\) \{$/,/^}$/' "${INSTALL}" >"${work}/setup_bootstrap.sh"
source "${work}/setup_bootstrap.sh"

passes=0
fails=0

check() {
    local label="${1}"
    local actual="${2}"
    local expected="${3}"

    if [ "${actual}" = "${expected}" ]; then
        passes=$((passes + 1))
        printf "  PASS  %s\n" "${label}"
    else
        fails=$((fails + 1))
        printf "  FAIL  %s\n" "${label}"
        diff <(echo "${expected}") <(echo "${actual}")
    fi
}

# Create the file when it does not exist yet.
missing="${work}/missing_rc"
setup_bootstrap "${missing}" "${SNIPPET}"
check "creates a missing file" "$(cat "${missing}")" "# Begin dot-star bootstrap.
${SNIPPET}
# End dot-star bootstrap."

# Append the block when the file carries none.
blockless="${work}/blockless_rc"
printf 'export PATH="/opt/bin:$PATH"\n' >"${blockless}"
setup_bootstrap "${blockless}" "${SNIPPET}"
check "appends to a blockless file" "$(cat "${blockless}")" "export PATH=\"/opt/bin:\$PATH\"
# Begin dot-star bootstrap.
${SNIPPET}
# End dot-star bootstrap."

# Leave the block alone when another installer appended below it.
midfile="${work}/midfile_rc"
cat >"${midfile}" <<EOF
export EDITOR=vim
# Begin dot-star bootstrap.
${SNIPPET}
# End dot-star bootstrap.

# Added by Some CLI installer
export PATH="/opt/other/bin:\$PATH"
EOF
before="$(cat "${midfile}")"
setup_bootstrap "${midfile}" "${SNIPPET}"
check "leaves the block where it sits" "$(cat "${midfile}")" "${before}"

setup_bootstrap "${midfile}" "${SNIPPET}"
check "stays idempotent on a second run" "$(cat "${midfile}")" "${before}"

# Rewrite a changed snippet without moving the block.
setup_bootstrap "${midfile}" 'source ~/.dot-star/bootstrap/.bash_profile'
check "updates the snippet in place" "$(cat "${midfile}")" 'export EDITOR=vim
# Begin dot-star bootstrap.
source ~/.dot-star/bootstrap/.bash_profile
# End dot-star bootstrap.

# Added by Some CLI installer
export PATH="/opt/other/bin:$PATH"'

# Collapse duplicate blocks and drop a stray footer.
messy="${work}/messy_rc"
cat >"${messy}" <<EOF
# End dot-star bootstrap.
export EDITOR=vim
# Begin dot-star bootstrap.
stale snippet
# End dot-star bootstrap.
export LANG=en_US.UTF-8
# Begin dot-star bootstrap.
another stale snippet
# End dot-star bootstrap.
EOF
setup_bootstrap "${messy}" "${SNIPPET}"
check "collapses duplicates and stray footers" "$(cat "${messy}")" "export EDITOR=vim
# Begin dot-star bootstrap.
${SNIPPET}
# End dot-star bootstrap.
export LANG=en_US.UTF-8"

# Write through a symlinked rc file without replacing the symlink.
target="${work}/linked_target"
link="${work}/linked_rc"
printf 'export EDITOR=vim\n' >"${target}"
ln -s "${target}" "${link}"
setup_bootstrap "${link}" "${SNIPPET}"

if [ -L "${link}" ]; then
    passes=$((passes + 1))
    printf "  PASS  %s\n" "keeps the symlink intact"
else
    fails=$((fails + 1))
    printf "  FAIL  %s\n" "keeps the symlink intact"
fi

check "writes through the symlink" "$(cat "${target}")" "export EDITOR=vim
# Begin dot-star bootstrap.
${SNIPPET}
# End dot-star bootstrap."

# Lead the markers with the given comment syntax and rewrite through them on a second run.
lua="${work}/init.lua"
printf "require('functions')\n" >"${lua}"
setup_bootstrap "${lua}" "require('stale')" '--'
setup_bootstrap "${lua}" "require('fresh')" '--'
check "takes a comment leader for the markers" "$(cat "${lua}")" "require('functions')
-- Begin dot-star bootstrap.
require('fresh')
-- End dot-star bootstrap."

# Pull drop_requires_shadowing_block out of install.sh.
awk '/^drop_requires_shadowing_block\(\) \{$/,/^}$/' "${INSTALL}" >"${work}/drop_requires_shadowing_block.sh"
source "${work}/drop_requires_shadowing_block.sh"

# Drop a require above the block that the block also makes, keeping the machine's own lines.
shadowed="${work}/shadowed_init.lua"
cat >"${shadowed}" <<'EOF'
require('functions')
require('clock')
greeting = 'hello'
-- Begin dot-star bootstrap.
package.path = '/dot-star/?.lua;' .. package.path
require('clock')
-- End dot-star bootstrap.
EOF
drop_requires_shadowing_block "${shadowed}" "bootstrap" 2>/dev/null
check "drops a require the block shadows" "$(cat "${shadowed}")" "require('functions')
greeting = 'hello'
-- Begin dot-star bootstrap.
package.path = '/dot-star/?.lua;' .. package.path
require('clock')
-- End dot-star bootstrap."

shadowed_before="$(cat "${shadowed}")"
drop_requires_shadowing_block "${shadowed}" "bootstrap" 2>/dev/null
check "leaves a healed file alone" "$(cat "${shadowed}")" "${shadowed_before}"

# Insert a first-time block above the anchor rather than at the end of the file.
ANCHOR='^[[:space:]]*(source|\.)[[:space:]]+.*oh-my-zsh\.sh'
ZSTYLE="zstyle ':omz:alpha:lib:git' async-prompt no"
anchored="${work}/anchored_rc"
cat >"${anchored}" <<EOF
ZSH_THEME="kennethreitz"
source \$ZSH/oh-my-zsh.sh
export EDITOR=vim
EOF
setup_bootstrap "${anchored}" "${ZSTYLE}" '#' 'zsh prompt' "${ANCHOR}"
check "inserts above the anchor" "$(cat "${anchored}")" "ZSH_THEME=\"kennethreitz\"
# Begin dot-star zsh prompt.
${ZSTYLE}
# End dot-star zsh prompt.

source \$ZSH/oh-my-zsh.sh
export EDITOR=vim"

anchored_before="$(cat "${anchored}")"
setup_bootstrap "${anchored}" "${ZSTYLE}" '#' 'zsh prompt' "${ANCHOR}"
check "leaves an anchored block where it sits" "$(cat "${anchored}")" "${anchored_before}"

# Keep a named block clear of the default one in the same file.
setup_bootstrap "${anchored}" "${SNIPPET}"
check "keeps two named blocks apart" "$(cat "${anchored}")" "ZSH_THEME=\"kennethreitz\"
# Begin dot-star zsh prompt.
${ZSTYLE}
# End dot-star zsh prompt.

source \$ZSH/oh-my-zsh.sh
export EDITOR=vim
# Begin dot-star bootstrap.
${SNIPPET}
# End dot-star bootstrap."

# Fall back to appending when no line matches the anchor.
anchorless="${work}/anchorless_rc"
printf 'export EDITOR=vim\n' >"${anchorless}"
setup_bootstrap "${anchorless}" "${ZSTYLE}" '#' 'zsh prompt' "${ANCHOR}"
check "appends when the anchor is missing" "$(cat "${anchorless}")" "export EDITOR=vim
# Begin dot-star zsh prompt.
${ZSTYLE}
# End dot-star zsh prompt."

# Pull ensure_symlink and the helpers it calls out of install.sh.
for helper in _resume_xtrace warn is_clean_tracked ensure_symlink; do
    awk "/^${helper}\\(\\) \\{\$/,/^}\$/" "${INSTALL}" >"${work}/${helper}.sh"
    source "${work}/${helper}.sh"
done

# Keep warn from turning xtrace on, which would flood the test output.
DOT_STAR_PROFILE=1
WARNINGS=()
DOT_STAR="${work}/dot-star"
DOT_STAR_ROOT="${DOT_STAR}"

git init --quiet "${DOT_STAR}"
printf 'shared\n' >"${DOT_STAR}/clean_rc"
printf 'shared\n' >"${DOT_STAR}/edited_rc"
git -C "${DOT_STAR}" add -- clean_rc edited_rc
git \
    -C "${DOT_STAR}" \
    -c user.name=test \
    -c user.email=test@example.com \
    commit \
    --quiet \
    --message "Add fixtures"
printf 'shared\n' >"${DOT_STAR}/untracked_rc"

# Move a differing file over its clean repo copy and link it.
moved="${work}/home_clean_rc"
printf 'machine\n' >"${moved}"
ensure_symlink "${DOT_STAR}/clean_rc" "${moved}" 2>/dev/null
check "links a moved file to the repo copy" "$(readlink "${moved}")" "${DOT_STAR}/clean_rc"
check "moves the machine's content into the repo" "$(cat "${DOT_STAR}/clean_rc")" "machine"
check "warns to review the moved file" "${#WARNINGS[@]}" "1"

# Leave the file alone when the repo copy has uncommitted edits.
printf 'uncommitted\n' >"${DOT_STAR}/edited_rc"
kept="${work}/home_edited_rc"
printf 'machine\n' >"${kept}"
ensure_symlink "${DOT_STAR}/edited_rc" "${kept}" 2>/dev/null
check "keeps the file over an edited repo copy" "$(cat "${kept}")" "machine"
check "keeps the repo copy's edits" "$(cat "${DOT_STAR}/edited_rc")" "uncommitted"

# Leave the file alone when the repo copy is untracked.
untracked="${work}/home_untracked_rc"
printf 'machine\n' >"${untracked}"
ensure_symlink "${DOT_STAR}/untracked_rc" "${untracked}" 2>/dev/null
check "keeps the file over an untracked repo copy" "$(cat "${untracked}")" "machine"
check "keeps the untracked repo copy" "$(cat "${DOT_STAR}/untracked_rc")" "shared"

# Build a fake installer from the real lock block, holding the lock long enough for a second run to collide.
lock_home="${work}/lock_home"
mkdir -p "${lock_home}"
lock="${lock_home}/.dot-star-install.lock"
fake_install="${work}/fake_install.sh"
awk '/^# Hold a lock for the whole run/,/^trap .*EXIT$/' "${INSTALL}" >"${fake_install}"
echo 'sleep 2' >>"${fake_install}"

# Skip a second run while the first holds the lock.
HOME="${lock_home}" bash "${fake_install}" 2>/dev/null &
first=$!
sleep 0.5
HOME="${lock_home}" bash "${fake_install}" 2>/dev/null
check "skips while another run holds the lock" "$?" "1"
wait "${first}"
check "releases the lock on a clean exit" "$(readlink "${lock}")" ""

# Release the lock on Ctrl+C. Job control puts the run in its own process group with SIGINT live, like a foreground tab.
set -m
HOME="${lock_home}" bash "${fake_install}" &
first=$!
sleep 0.5
kill -INT -- "-${first}"
wait "${first}" 2>/dev/null
check "exits as interrupted on Ctrl+C" "$?" "130"
set +m
check "releases the lock on Ctrl+C" "$(readlink "${lock}")" ""

# Clear a lock left by a process that no longer runs.
ln -s 999999 "${lock}"
HOME="${lock_home}" bash "${fake_install}" 2>/dev/null
check "takes over a lock from a dead process" "$?" "0"

# Run the caller's marker cleanup, which the lock's trap replaces.
marker="${lock_home}/install.pid"
marker_install="${work}/marker_install.sh"
echo "$$" >"${marker}"
{
    printf 'clear_install_marker() {\n    rm -f "%s"\n}\n' "${marker}"
    cat "${fake_install}"
} >"${marker_install}"
HOME="${lock_home}" bash "${marker_install}" 2>/dev/null
check "clears the caller's run marker on exit" "$([[ -e "${marker}" ]] && echo kept || echo cleared)" "cleared"

# Build a fake top-level run from the real marker and lock blocks, so a run that loses the lock meets a live marker.
TOP_INSTALL="${SCRIPT_DIR}/../install.sh"
state_home="${work}/state_home"
race_marker="${state_home}/dot-star/install.pid"
race_install="${work}/race_install.sh"
{
    awk '/^install_marker=/,/^trap clear_install_marker EXIT$/' "${TOP_INSTALL}"
    cat "${fake_install}"
} >"${race_install}"

# Keep the lock holder's marker when a second run loses the lock and exits.
XDG_STATE_HOME="${state_home}" HOME="${lock_home}" bash "${race_install}" 2>/dev/null &
first=$!
sleep 0.5
XDG_STATE_HOME="${state_home}" HOME="${lock_home}" bash "${race_install}" 2>/dev/null
check "keeps the lock holder's marker when a second run loses the lock" "$(cat "${race_marker}" 2>/dev/null)" "${first}"
wait "${first}"
check "clears the lock holder's marker on exit" "$([[ -e "${race_marker}" ]] && echo kept || echo cleared)" "cleared"

echo ""
echo "${passes} passed, ${fails} failed"

if [ "${fails}" -gt 0 ]; then
    exit 1
fi
