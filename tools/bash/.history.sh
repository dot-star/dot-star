# Ignore duplicate commands and commands that start with spaces.
export HISTCONTROL=ignoredups:ignorespace

# Increase size of bash history.
export HISTSIZE=32768
export HISTFILESIZE="${HISTSIZE}"

# Save each command to history right after it runs. Keep the old
# PROMPT_COMMAND after it, or new tabs won't reopen in the same directory.
# Prepend only once, so reloading the profile doesn't stack copies.
if [[ "${PROMPT_COMMAND}" != *"history -a"* ]]; then
    PROMPT_COMMAND="history -a${PROMPT_COMMAND:+; ${PROMPT_COMMAND}}"
fi
