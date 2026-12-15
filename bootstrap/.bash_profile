#!/usr/bin/env bash

CWD="${PWD}"

if [[ -n "${BASH_VERSION}" ]]; then
    DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
elif [[ -n "${ZSH_VERSION}" ]]; then
    DIR="${0:h}"
fi

cd "${DIR}"
cd ..

# source "tools/bash/.timer.sh"

# Flag any file that fails to source, so the first prompt keeps its error on screen instead of running `s` over it.
DOTSTAR_STARTUP_FAILED=0

# Source first, so the countdown shows before the rest of the startup runs.
source "tools/ghostty/.redirect_terminal_to_ghostty.sh" || DOTSTAR_STARTUP_FAILED=1

source "tools/bash/.config.sh" || DOTSTAR_STARTUP_FAILED=1
source "tools/bash/.requires.sh" || DOTSTAR_STARTUP_FAILED=1
source "tools/bash/.confirm_prompts.sh" || DOTSTAR_STARTUP_FAILED=1
source "tools/bash/.aliases.sh" || DOTSTAR_STARTUP_FAILED=1

if [[ -n "${ZSH_VERSION}" ]]; then
    source "tools/zsh/.aliases.sh" || DOTSTAR_STARTUP_FAILED=1
fi

if [[ -n "${BASH_VERSION}" ]]; then
    source "tools/bash/.behavior.sh" || DOTSTAR_STARTUP_FAILED=1
fi

source "ai/.aliases.sh" || DOTSTAR_STARTUP_FAILED=1
source "tools/bash/.cd.sh" || DOTSTAR_STARTUP_FAILED=1
source "tools/bash/.data_analysis.sh" || DOTSTAR_STARTUP_FAILED=1
source "tools/bash/.data_transform.sh" || DOTSTAR_STARTUP_FAILED=1
source "tools/bash/.history.sh" || DOTSTAR_STARTUP_FAILED=1
source "tools/bash/.path.sh" || DOTSTAR_STARTUP_FAILED=1
source "tools/bash/.pomodoro.sh" || DOTSTAR_STARTUP_FAILED=1

if [[ -n "${BASH_VERSION}" ]]; then
    # Draw the prompt with Starship; skip it until post_install.sh has installed it, leaving bash's default prompt.
    if command -v starship >/dev/null; then
        eval "$(starship init bash)" || DOTSTAR_STARTUP_FAILED=1
    fi
fi

source "tools/bash/.safer_rm.sh" || DOTSTAR_STARTUP_FAILED=1
source "tools/bat/.aliases.sh" || DOTSTAR_STARTUP_FAILED=1
source "tools/brew/.aliases.sh" || DOTSTAR_STARTUP_FAILED=1
source "tools/coffeescript/.aliases.sh" || DOTSTAR_STARTUP_FAILED=1
source "tools/django/.aliases.sh" || DOTSTAR_STARTUP_FAILED=1
source "tools/docker/.aliases.sh" || DOTSTAR_STARTUP_FAILED=1
source "tools/glow/.aliases.sh" || DOTSTAR_STARTUP_FAILED=1
source "tools/hammerspoon/.aliases.sh" || DOTSTAR_STARTUP_FAILED=1
source "tools/lazygit/.aliases.sh" || DOTSTAR_STARTUP_FAILED=1
source "tools/lynx/.aliases.sh" || DOTSTAR_STARTUP_FAILED=1
source "tools/node/.aliases.sh" || DOTSTAR_STARTUP_FAILED=1
source "tools/php/.aliases.sh" || DOTSTAR_STARTUP_FAILED=1
source "tools/python/.aliases.sh" || DOTSTAR_STARTUP_FAILED=1
source "tools/sass/.aliases.sh" || DOTSTAR_STARTUP_FAILED=1
source "tools/ssh/.aliases.sh" || DOTSTAR_STARTUP_FAILED=1
source "tools/vim/.aliases.sh" || DOTSTAR_STARTUP_FAILED=1
source "tools/version_control/.aliases.sh" || DOTSTAR_STARTUP_FAILED=1
source "tools/virtualenv/.aliases.sh" || DOTSTAR_STARTUP_FAILED=1
source "tools/quilt/.aliases.sh" || DOTSTAR_STARTUP_FAILED=1
source "tools/bash/.conditionals.sh" || DOTSTAR_STARTUP_FAILED=1
source "tools/bash/.settings.sh" || DOTSTAR_STARTUP_FAILED=1
source "tools/bash/.extra.sh" || DOTSTAR_STARTUP_FAILED=1

# Source after the extras, so the repos `extra.sh` lists are in place when the startup run begins.
source "tools/version_control/.rebase_listed_repos_in_background.sh" || DOTSTAR_STARTUP_FAILED=1
source "tools/bash/.install_check.sh" || DOTSTAR_STARTUP_FAILED=1
\cd "${CWD}"
if is_ssh; then
    if [[ -z "${BYOBU_WINDOW_NAME}" ]]; then
        if which "byobu" &>/dev/null; then
            byobu
        fi
    fi
fi
