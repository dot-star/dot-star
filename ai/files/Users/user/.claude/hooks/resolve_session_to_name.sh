#!/usr/bin/env bash
#
# Print the name of the one live Claude session on the given terminal, or whose
# id starts with the given id or id prefix (the statusline shows both), so
# SendMessage can address it: ListAgents lists sessions by name alone.
#
# Usage:
#   resolve_session_to_name.sh ttys003
#   resolve_session_to_name.sh 1234567
#
# Exits nonzero with a reason on stderr:
#   1 - Report bad usage.
#   2 - Report that no live session matches.
#   3 - Report that several live sessions match.
#   4 - Report that the matching registry file lacks a name.

set -euo pipefail

source "$(dirname -- "${BASH_SOURCE[0]}")/print_process_tty.inc.sh"

if [[ "$#" -ne 1 ]]; then
    echo "Usage: $(basename "$0") <terminal name, session id or id prefix>" >&2
    exit 1
fi

# Lowercase with tr: macOS ships bash 3.2, which lacks ${var,,}.
reference="$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')"

if [[ -z "${reference}" ]]; then
    echo "Empty session reference" >&2
    exit 1
fi

# Succeed when the reference names this session, by terminal or by id prefix.
is_referenced_session() {
    local pid="$1"
    local session_id="$2"

    if [[ "${reference}" == "ttys"* ]]; then
        [[ "$(print_process_tty "${pid}")" == "${reference}" ]]
    else
        [[ "${session_id}" == "${reference}"* ]]
    fi
}

matches=()
names=()
for registry in "${HOME}/.claude/sessions/"*".json"; do
    if [[ ! -f "${registry}" ]]; then
        continue
    fi

    {
        IFS= read -r -d '' pid
        IFS= read -r -d '' name
        IFS= read -r -d '' session_id
    } < <(
        command jq \
            --raw-output0 \
            '(.pid // "" | tostring), .name // "", (.sessionId // "" | ascii_downcase)' \
            "${registry}"
    )

    if ! kill -0 "${pid}" 2>/dev/null; then
        continue
    elif ! is_referenced_session "${pid}" "${session_id}"; then
        continue
    fi

    matches+=("${registry}")
    names+=("${name}")
done

if [[ "${#matches[@]}" -eq 0 ]]; then
    echo "No live session matches \"${reference}\"" >&2
    exit 2
elif [[ "${#matches[@]}" -gt 1 ]]; then
    echo "Several live sessions match \"${reference}\"; give the full id:" >&2
    for index in "${!matches[@]}"; do
        echo "- \"${names[${index}]}\" (${matches[${index}]})" >&2
    done
    exit 3
elif [[ -z "${names[0]}" ]]; then
    echo "${matches[0]} lacks a name field; the registry format may have changed" >&2
    exit 4
fi

printf '%s\n' "${names[0]}"
