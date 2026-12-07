#!/usr/bin/env bash
#
# SessionStart hook: warn when dot-star or the session's own repo is marked
# bare, so the session raises it before a commit or land fails with an error
# that never names the cause. Print the report on stdout and exit 0, so it
# lands in the session's context; stay silent when both repos are healthy.

set -euo pipefail

report_wrongly_bare_repo="${HOME}/.dot-star/tools/version_control/report_wrongly_bare_repo.sh"

dot_star_report="$("${report_wrongly_bare_repo}" "${HOME}/.dot-star" || true)"
session_report="$("${report_wrongly_bare_repo}" "${PWD}" || true)"

if [[ -n "${dot_star_report}" ]]; then
    echo "${dot_star_report}"
fi

if [[ -z "${session_report}" ]]; then
    exit 0

# Skip the session's report when it names the same repo, as it does in a session inside dot-star.
elif [[ "${session_report}" == "${dot_star_report}" ]]; then
    exit 0
fi

echo "${session_report}"
