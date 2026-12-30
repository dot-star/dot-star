#!/usr/bin/env bash
#
# Run zizmor with a GitHub token, so a local commit gets the online audits CI
# runs. Borrow the token from `gh` when the environment holds none.
#
# Fall back to the offline audits when there is no token or GitHub can't be
# reached, so a commit still works without a network.
#
# Usage: script/run_zizmor_like_ci.sh [<zizmor arg> ...]

set -euo pipefail

if [[ -n "${GH_TOKEN:-}" ]]; then
    exec zizmor "$@"
fi

if ! GH_TOKEN="$(gh auth token 2>/dev/null)"; then
    echo "No GitHub token; running zizmor's offline audits only." >&2
    exec zizmor --offline "$@"
fi
export GH_TOKEN

if zizmor "$@"; then
    exit 0
else
    zizmor_status=$?
fi

# Retry offline only when zizmor itself broke; findings exit with a higher status.
if [[ "${zizmor_status}" -eq 1 ]]; then
    echo "zizmor's online audits failed to run; running the offline ones only." >&2
    exec zizmor --offline "$@"
fi

exit "${zizmor_status}"
