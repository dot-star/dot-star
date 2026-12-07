#!/usr/bin/env bash

# Open a Ghostty tab in the front window for each candidate-version mini repo,
# so each one is a tab away from its `d`, then hand focus back to the tab that
# was selected.
#
# Usage:
#   open_version_tabs.sh <version_dir> [<version_dir> ...]
#
# Exits 1 outside Ghostty, whose scripting is what opens a tab, so the caller
# can fall back to handing over a `cd`.

set -euo pipefail

if [[ "${#}" -eq 0 ]]; then
    echo "usage: open_version_tabs.sh <version_dir> [<version_dir> ...]" >&2
    exit 2
fi

if [[ "${TERM_PROGRAM:-}" != "ghostty" ]]; then
    echo "open_version_tabs.sh: not in Ghostty; open the version dirs by hand." >&2
    exit 1
fi

for version_dir in "${@}"; do
    if [[ ! -d "${version_dir}" ]]; then
        echo "open_version_tabs.sh: no such directory \"${version_dir}\"" >&2
        exit 1
    fi
done

osascript - "${@}" >/dev/null <<'APPLESCRIPT'
on run argv
    tell application "Ghostty"
        set original_tab to selected tab of front window
        repeat with version_dir in argv
            set surface_config to new surface configuration
            set initial working directory of surface_config to (version_dir as text)
            new tab in front window with configuration surface_config
        end repeat
        select tab original_tab
    end tell
end run
APPLESCRIPT
