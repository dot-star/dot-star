#!/usr/bin/env bash
#
# Run a test suite with the variables git sets for its hooks cleared. A
# pre-commit hook inherits GIT_DIR and friends, which aim a suite's scratch
# `git -C <dir> init` at the real repo and can turn it bare.
#
# Usage: script/run_test_without_outer_git_env.sh <command> [<arg> ...]

set -euo pipefail

for name in $(compgen -e); do
    if [[ "${name}" == GIT_* ]]; then
        unset "${name}"
    fi
done

exec "$@"
