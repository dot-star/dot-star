# Tell a test's scratch repo from a real one, so the global git hooks can skip
# the scratch one. Source this; do not execute it.

# Succeed when the current repo sits under the temp dir `mktemp` uses, where tests make their repos.
is_scratch_repo() {
    local repo_root
    repo_root="$(cd "$(git rev-parse --show-toplevel)" && pwd -P)"
    local temp_root
    temp_root="$(cd "${TMPDIR:-/tmp}" 2>/dev/null && pwd -P)"

    # Treat an unresolvable temp dir as no scratch area, since an empty root would match every repo.
    if [[ -z "${temp_root}" ]]; then
        return 1
    elif [[ "${repo_root}/" == "${temp_root%/}/"* ]]; then
        return 0
    else
        return 1
    fi
}
