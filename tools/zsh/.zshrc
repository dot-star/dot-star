#!/usr/bin/env zsh
# Record when this file started loading; the startup timer near the end measures the gap to the first prompt.
zmodload zsh/datetime
typeset -g zsh_startup_start=$EPOCHREALTIME

# Time each named startup phase, so a slow start's investigation opens with a breakdown instead of a guess.
typeset -ga zsh_startup_phases
typeset -gi zsh_startup_phases_ms=0
typeset -g zsh_startup_phase_start=$zsh_startup_start
zsh_startup_mark() {
    local label="$1"
    local now=$EPOCHREALTIME
    local -i elapsed_ms=$(((now - zsh_startup_phase_start) * 1000))

    zsh_startup_phases+=("${label} ${elapsed_ms} ms")
    zsh_startup_phases_ms+=elapsed_ms
    zsh_startup_phase_start=$now
}

# Update oh-my-zsh in the background; a foreground update holds the first prompt for its network pull.
zstyle ':omz:update' mode background-alpha

# If you come from bash you might have to change your $PATH.
# export PATH=$HOME/bin:/usr/local/bin:$PATH

# Path to your oh-my-zsh installation.
export ZSH="$HOME/.oh-my-zsh"

# Load no oh-my-zsh theme; Starship draws the prompt, set up after oh-my-zsh loads.
ZSH_THEME=""

# Uncomment the following line to use case-sensitive completion.
# CASE_SENSITIVE="true"

# Uncomment the following line to use hyphen-insensitive completion.
# Case-sensitive completion must be off. _ and - will be interchangeable.
# HYPHEN_INSENSITIVE="true"

# Uncomment one of the following lines to change the auto-update behavior
#zstyle ':omz:update' mode disabled  # disable automatic updates
#zstyle ':omz:update' mode auto      # update automatically without asking
#zstyle ':omz:update' mode reminder  # just remind me to update when it's time

# Uncomment the following line to change how often to auto-update (in days).
# zstyle ':omz:update' frequency 13

# Uncomment the following line if pasting URLs and other text is messed up.
# DISABLE_MAGIC_FUNCTIONS="true"

# Uncomment the following line to disable colors in ls.
# DISABLE_LS_COLORS="true"

# Uncomment the following line to disable auto-setting terminal title.
# DISABLE_AUTO_TITLE="true"

# Uncomment the following line to enable command auto-correction.
# ENABLE_CORRECTION="true"

# Uncomment the following line to display red dots whilst waiting for completion,
# or set another string (e.g. "%F{yellow}waiting...%f"). Avoid it with multiline
# prompts in zsh < 5.7.1 (see #5765).
#COMPLETION_WAITING_DOTS="true"

# Uncomment the following line if you want to disable marking untracked files
# under VCS as dirty. This makes repository status check for large repositories
# much, much faster.
# DISABLE_UNTRACKED_FILES_DIRTY="true"

# Uncomment the following line to change the history command's timestamp,
# to "mm/dd/yyyy", "dd.mm.yyyy", "yyyy-mm-dd" or a strftime format.
#HIST_STAMPS="mm/dd/yyyy"

# Would you like to use another custom folder than $ZSH/custom?
# ZSH_CUSTOM=/path/to/new-custom-folder

# List the plugins to load: standard ones in $ZSH/plugins/, custom ones in
# $ZSH_CUSTOM/plugins/. Add wisely, since too many slow startup.
plugins=(git)

# Give login and non-login shells the same fpath; oh-my-zsh rebuilds its completion dump whenever fpath changes.
typeset -U fpath
fpath=(/opt/homebrew/share/zsh/site-functions $fpath)

# Drop oh-my-zsh's dirs inherited through FPATH (brew shellenv exports it), so oh-my-zsh re-adds them in a fresh tab's order.
# Keep fpath identical in nested shells; a reorder invalidates the shared completion dump.
fpath=(${fpath:#${ZSH}/*})

# Load this device's pre-oh-my-zsh overrides, so it can change ZSH_THEME and plugins.
if [[ -r ~/.zshrc.pre.local ]]; then
    source ~/.zshrc.pre.local
fi

source $ZSH/oh-my-zsh.sh
zsh_startup_mark "oh-my-zsh"

# Drop the hostname from the window title; oh-my-zsh resets it on load, so set it after the source.
# Drop the user name too when it's the generic "user", which tells tabs nothing.
if [[ "${USER}" == "user" ]]; then
    ZSH_THEME_TERM_TITLE_IDLE="%~"
else
    ZSH_THEME_TERM_TITLE_IDLE="%n@%~"
fi

# User configuration

# export MANPATH="/usr/local/man:$MANPATH"

# You may need to manually set your language environment
# export LANG=en_US.UTF-8

# Preferred editor for local and remote sessions
# if [[ -n $SSH_CONNECTION ]]; then
#   export EDITOR='vim'
# else
#   export EDITOR='mvim'
# fi

# Compilation flags
# export ARCHFLAGS="-arch x86_64"

# Set personal aliases here, overriding oh-my-zsh's libs, plugins and themes,
# or define them in ZSH_CUSTOM. Run `alias` for the full list. For example:
#alias zshconfig="mate ~/.zshrc"
#alias ohmyzsh="mate ~/.oh-my-zsh"

# Source a tool's generated init script from a cache, so startup skips running the tool.
# Key the cache on the binary's resolved path and arguments; a Homebrew upgrade changes the path.
source_cached_init() {
    local name="$1"
    shift
    local binary="${commands[$1]}"
    local cache_file="${XDG_CACHE_HOME:-${HOME}/.cache}/dot-star/${name}.zsh"
    local cache_key
    local cached_key=""

    if [[ -z "${binary}" ]]; then
        return 1
    fi

    cache_key="# ${binary:A} ${*:2}"
    if [[ -r "${cache_file}" ]]; then
        read -r cached_key <"${cache_file}"
    fi

    if [[ "${cached_key}" != "${cache_key}" ]]; then
        mkdir -p "${cache_file:h}"

        # Write to a per-shell temp file, so tabs opening at once never source a half-written cache.
        if ! {
            print -r -- "${cache_key}"
            "$@"
        } >"${cache_file}.$$"; then
            rm -f "${cache_file}.$$"
            return 1
        fi
        mv -f "${cache_file}.$$" "${cache_file}"
    fi
    source "${cache_file}"
}

# Draw the prompt with Starship; skip it until post_install.sh has installed it, leaving zsh's default prompt.
if command -v starship >/dev/null; then
    source_cached_init starship starship init zsh --print-full-init
fi
zsh_startup_mark "starship"

# Gate on ~/.fzf.zsh, the fzf installer's output; the installer also skips re-adding its source line while this path appears here.
if [[ -f ~/.fzf.zsh ]]; then
    source_cached_init fzf fzf --zsh
fi
zsh_startup_mark "fzf"

# Begin dot-star bootstrap.
[[ -r ~/.dot-star/bootstrap/.bash_profile ]] && source ~/.dot-star/bootstrap/.bash_profile
# End dot-star bootstrap.
zsh_startup_mark "dot-star bootstrap"

# Clear claude session variables inherited from a session that has exited.
# An app launched from inside a session (Hammerspoon, a relaunched terminal) hands them to every shell it opens.
clear_stale_claude_marker() {
    if [[ -z "${CLAUDE_PID}" ]]; then
        # Skip; this shell inherited no session.
        return 0
    elif [[ "$(ps -o comm= -p "${CLAUDE_PID}")" == "claude" ]]; then
        # Skip; this shell runs inside a live session.
        return 0
    fi

    # Log the holders without printing them; this shell is clean once the variables go.
    # Run in the background; the scan of every process would hold up the first prompt.
    claude_stale_marker_log "cleared at shell start" &>/dev/null &|
    unset -m 'CLAUDE*'
}
clear_stale_claude_marker
unfunction clear_stale_claude_marker

export NVM_DIR="$HOME/.nvm"

# Put the default alias's newest install on PATH without loading nvm, so the lazy loader can skip `nvm use`.
if [[ -r "${NVM_DIR}/alias/default" ]]; then
    nvm_default_bin=("${NVM_DIR}"/versions/node/v$(<"${NVM_DIR}/alias/default")*/bin(Nn[-1]))
    if [[ -n "${nvm_default_bin}" ]]; then
        export PATH="${nvm_default_bin}:${PATH}"
    fi
    unset nvm_default_bin
fi

# Update(Jan 2026): Nvm is now lazy loaded via the alias in "node/.aliases.sh".
# The following line has been commented out and moved to the alias:
# [ -s "/opt/homebrew/opt/nvm/nvm.sh" ] && \. "/opt/homebrew/opt/nvm/nvm.sh"  # This loads nvm
[ -s "/opt/homebrew/opt/nvm/etc/bash_completion.d/nvm" ] && \. "/opt/homebrew/opt/nvm/etc/bash_completion.d/nvm" # This loads nvm bash_completion

# eval "$(_PIPENV_COMPLETE=zsh_source pipenv)"

# eval "$(pyenv init --path)"
# eval "$(pyenv init -)"
# eval "$(pyenv virtualenv-init -)"

# Added by Antigravity CLI installer
export PATH="/Users/user/.local/bin:$PATH"

# Open a Claude window investigating a slow start, then hand focus back to this window.
zsh_startup_investigate() {
    local elapsed_ms="$1"
    local login_shell="no"
    local parent_process
    local -i rest_ms
    local load_average
    local task

    # Capture how this shell started; the slowest cause so far only hit shells nested in another shell.
    if [[ -o login ]]; then
        login_shell="yes"
    fi
    parent_process="$(ps -o comm= -p "${PPID}")"

    # Count what no mark covers (the rest of .zshrc and the precmd hooks) as one last phase, net of the credited status run.
    rest_ms=$((elapsed_ms - zsh_startup_phases_ms))
    zsh_startup_phases+=("rest of .zshrc and precmd hooks ${rest_ms} ms")

    # Capture machine load, since a start slowed by other work looks the same as one slowed by the rc files.
    load_average="$(zsh_startup_load_average)"

    task="zsh startup took ${elapsed_ms} ms before the first prompt."
    task+=" SHLVL=${SHLVL}, login shell: ${login_shell}, parent process: ${parent_process}, cwd: ${PWD}."
    task+=" Phases: ${(j:, :)zsh_startup_phases}."
    task+=" Load average: ${load_average}."
    task+=" Find what made this start slow and propose a fix."
    ~/.dot-star/ai/claude/open_investigation_window.sh \
        zsh_startup \
        "Investigate slow zsh startup" \
        "${task}"
}

# Print the 1, 5 and 15 minute load averages.
zsh_startup_load_average() {
    local -a load

    if [[ -r /proc/loadavg ]]; then
        load=($(</proc/loadavg))
        print -r -- "${load[1,3]}"
    else
        # Drop the braces macOS wraps around the values.
        load=($(sysctl -n vm.loadavg))
        print -r -- "${load[2,4]}"
    fi
}

# Report whether a dot-star install or update is running; its brew and package work slows any shell it overlaps.
zsh_startup_install_running() {
    local marker="${XDG_STATE_HOME:-${HOME}/.local/state}/dot-star/install.pid"
    local pid

    if [[ ! -r "${marker}" ]]; then
        return 1
    fi

    read -r pid <"${marker}"

    # Treat a marker left by a killed run as no install.
    kill -0 "${pid}" 2>/dev/null
}

# Report whether this shell rebuilt oh-my-zsh's completion dump; each oh-my-zsh update forces one full rebuild in the next shell.
zsh_startup_compdump_rebuilt() {
    local -a mtime

    zmodload -F zsh/stat b:zstat
    if ! zstat -A mtime +mtime -- "${ZSH_COMPDUMP}" 2>/dev/null; then
        return 1
    fi

    ((mtime[1] >= ${zsh_startup_start%.*}))
}

# Report whether this shell refreshed oh-my-zsh's day-old probe cache; the first shell after a day away also starts on a cold file cache.
zsh_startup_daily_cache_refreshed() {
    local -a mtime

    zmodload -F zsh/stat b:zstat
    if ! zstat -A mtime +mtime -- "${ZSH_CACHE_DIR}/appearance-probes" 2>/dev/null; then
        return 1
    fi

    ((mtime[1] >= ${zsh_startup_start%.*}))
}

# Print the gap between shell start and first prompt once it's long enough to notice, once per interactive shell.
zsh_startup_report() {
    # Stay silent while the start feels instant, warn once the wait is noticeable before typing, alert once it feels sluggish.
    local quiet_ms=300
    local warn_ms=500
    local alert_ms=1000
    local end=$EPOCHREALTIME
    local -i elapsed_ms
    local color=""
    local marker=""
    local limit=""
    local reset=""
    local note=""
    if [[ -n "${zsh_startup_start}" ]]; then
        elapsed_ms=$(((end - zsh_startup_start) * 1000))

        # Flag the gap the way the statusline flags context size: bare when healthy, budgeted against the alert mark past warn.
        if ((elapsed_ms >= alert_ms)); then
            color=$'\e[1;31m'
            marker="🚨"
            limit="/${alert_ms}"
            reset=$'\e[0m'
        elif ((elapsed_ms >= warn_ms)); then
            color=$'\e[33m'
            marker="⚠️"
            limit="/${alert_ms}"
            reset=$'\e[0m'
        fi

        if ((elapsed_ms >= warn_ms)); then
            if zsh_startup_install_running; then
                note=" · install running, not investigating"
            elif zsh_startup_compdump_rebuilt; then
                note=" · completion cache rebuilt, not investigating"
            elif zsh_startup_daily_cache_refreshed; then
                note=" · first shell today, not investigating"
            elif zsh_startup_investigate "${elapsed_ms}"; then
                note=" · opening investigation window"
            fi
        fi

        if ((elapsed_ms >= quiet_ms)); then
            printf '%s%s%d%s ms%s%s\n' \
                "${color}" \
                "${marker}" \
                "${elapsed_ms}" \
                "${limit}" \
                "${reset}" \
                "${note}"
        fi
    fi
    add-zsh-hook -d precmd zsh_startup_report
    unfunction zsh_startup_report
    unfunction zsh_startup_investigate
    unfunction zsh_startup_load_average
    unfunction zsh_startup_install_running
    unfunction zsh_startup_compdump_rebuilt
    unfunction zsh_startup_daily_cache_refreshed
    unfunction zsh_startup_mark
    unset zsh_startup_start
    unset zsh_startup_phases
    unset zsh_startup_phases_ms
    unset zsh_startup_phase_start
}
autoload -Uz add-zsh-hook
add-zsh-hook precmd zsh_startup_report

# Load this device's overrides last, so its PATH, variables and aliases win.
if [[ -r ~/.zshrc.post.local ]]; then
    source ~/.zshrc.post.local
fi
