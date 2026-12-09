alias zshrc="vim ${HOME}/.zshrc"

# Avoid duplicate history entries.
setopt hist_ignore_all_dups

# Recover from a removed cwd: cd to the nearest existing ancestor and re-emit
# OSC 7, so new tabs from here stop trying to cd into the dead path.
recover_dead_cwd() {
    if [[ -d "${PWD}" ]]; then
        return
    fi
    local target="${PWD}"
    while [[ -n "${target}" && ! -d "${target}" ]]; do
        target="${target%/*}"
    done
    cd "${target:-/}"

    # omz_termsupport_cwd already ran earlier in this precmd chain with the
    # dead PWD. Re-emit now so OSC 7 reflects the recovered cwd.
    if typeset -f omz_termsupport_cwd >/dev/null; then
        omz_termsupport_cwd
    fi
}
autoload -Uz add-zsh-hook
add-zsh-hook precmd recover_dead_cwd

# Count each command line run, so `rc_push_guard` can tell whether `s` ran
# right before `pus`; preexec skips empty lines. Start at 0 so the first
# prompt's `s` stamps too, keeping the count across a re-source.
: "${DOTSTAR_COMMAND_LINE_COUNT:=0}"
count_command_lines() {
    DOTSTAR_COMMAND_LINE_COUNT=$((DOTSTAR_COMMAND_LINE_COUNT + 1))
}
add-zsh-hook preexec count_command_lines

# Show version control status at a new shell's first prompt, so a tab or split
# opened inside a repo (e.g. a worktree) skips the habitual `s`.
status_on_first_prompt() {
    local status_start="${EPOCHREALTIME}"

    add-zsh-hook -d precmd status_on_first_prompt
    unfunction status_on_first_prompt

    # Skip the status when startup failed, since its clear would wipe the error.
    if [[ "${DOTSTAR_STARTUP_FAILED}" -eq 1 ]]; then
        :
    elif is_git; then
        conditional_s
    fi

    # Credit the status run back to zsh's startup timer, so a requested `s`
    # never reads as a slow start.
    if [[ -n "${zsh_startup_start}" ]]; then
        zsh_startup_start=$((zsh_startup_start + EPOCHREALTIME - status_start))
    fi
}
add-zsh-hook precmd status_on_first_prompt
