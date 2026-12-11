#!/usr/bin/env bash
#
# Run a test suite with the variables git sets for its hooks cleared. A
# pre-commit hook inherits GIT_DIR and friends, which aim a suite's scratch
# `git -C <dir> init` at the real repo and can turn it bare.
#
# Hide the machine's own git config too, so a suite sees the bare git CI runs.
#
# Usage: script/run_test_without_outer_git_env.sh <command> [<arg> ...]

set -euo pipefail

for name in $(compgen -e); do
    if [[ "${name}" == GIT_* ]]; then
        unset "${name}"
    fi
done

export GIT_CONFIG_GLOBAL="/dev/null"
export GIT_CONFIG_NOSYSTEM=1

# Refuse to guess an identity from the hostname, which macOS git manages and a CI runner can't.
export GIT_CONFIG_COUNT=1
export GIT_CONFIG_KEY_0="user.useConfigOnly"
export GIT_CONFIG_VALUE_0="true"

exec "$@"
