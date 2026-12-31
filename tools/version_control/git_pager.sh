#!/usr/bin/env bash
# Page git output with the current file's name pinned at the top of the screen.
# Fall back to less, which can't pin a per-file header, when ov isn't installed.
# Usage:
#   $ git diff --color=always | git_pager.sh        # Render a line diff with delta.
#   $ <render word diff> | git_pager.sh "words"     # Page a word diff as is.
#   $ GIT_PAGER_BANNER_LINES=2 git_pager.sh "words" # Pin the first lines too.

set -euo pipefail

diff_style="${1:-lines}"
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if ! command -v ov >/dev/null; then
    if [[ "${diff_style}" == "words" ]]; then
        # Keep the alternate screen (no --no-init) so the trackpad scrolls less.
        exec less --quit-if-one-screen --RAW-CONTROL-CHARS
    else
        exec delta
    fi
fi

# Leave the mouse to the terminal, so dragging still selects text.
ov_command=(
    "${script_dir}/page_diff_with_file_positions.py"
    ov
    --config "${script_dir}/git_pager_ov.yaml"
    --disable-mouse
    --header "${GIT_PAGER_BANNER_LINES:-0}"
    --quit-if-one-screen
    --section-header
)

if [[ "${diff_style}" == "words" ]]; then
    exec "${ov_command[@]}" \
        --section-delimiter "^diff --"
fi

# Pin delta's hunk header (`• path:line:`). Match the headings delta's own
# navigation does, so n and N still jump between files.
ov_command+=(
    --pattern "^(commit|added:|removed:|renamed:|Δ|•)"
    --regexp-search
    --section-delimiter "^•"
)

# Quote by hand, since macOS's bash garbles non-ASCII characters under %q.
printf -v quoted_ov_command "'%s' " "${ov_command[@]}"

# Drop delta's box around the header, which splits a long header into lines ov
# can't tell belong together, so ov pins and colors every wrapped row.
exec delta \
    --hunk-header-decoration-style "none" \
    --pager "${quoted_ov_command}"
