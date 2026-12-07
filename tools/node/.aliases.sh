unalias_node() {
    unalias node
    unalias npm
    unalias npx
    unalias nvm
}

load_nvm() {
    # Load nvm when this function is called.
    if [ -s "/opt/homebrew/opt/nvm/nvm.sh" ]; then
        \. "/opt/homebrew/opt/nvm/nvm.sh" --no-use
    fi

    # Switch to the default version unless an nvm-installed node is already on PATH; the switch is the slow part.
    if [[ "$(command -v node)" != "${NVM_DIR:-$HOME/.nvm}"/* ]]; then
        nvm use default >/dev/null
    fi
}

alias_node() {
    # Lazy-load nvm when node is called.
    unalias_node

    # ...because this is slow:
    load_nvm

    command node "${@}"
}

alias_npm() {
    # Lazy-load node when npm is called.
    unalias_node

    # ...because this is slow:
    load_nvm

    command npm "${@}"
}

alias_npx() {
    # Lazy-load nvm when npx is called.
    unalias_node

    # ...because this is slow:
    load_nvm

    command npx "${@}"
}

alias_nvm() {
    # Lazy-load nvm when nvm is called.
    unalias_node

    # ...because this is slow:
    load_nvm

    # Skip only the alias: nvm is a shell function, which `command` would skip too.
    \nvm "${@}"
}

alias node="alias_node"
alias npm="alias_npm"
alias npx="alias_npx"
alias nvm="alias_nvm"
