# Correct typos when using the `cd' command.
shopt -s cdspell

# Append to the history file, rather than overwriting it.
shopt -s histappend

# Match filename (globbing) in a case-insensitive fashion.
shopt -s nocaseglob

# Commented out due to the following error:
#     $ shopt -s autocd
#     -bash: shopt: autocd: invalid shell option name
# Type only the directory name to change into the directory.
# shopt -s autocd

# Use the typed text as the prefix when searching history up and down.
#
# Bind it here, not in .inputrc, since fzf makes readline ignore it there:
#   .inputrc
#   "\e[B": history-search-forward
#   "\e[A": history-search-backward
#
#   $ bind -P | grep "history-search-"
#   history-search-backward is not bound to any keys
#   history-search-forward is not bound to any keys
if is_interactive_shell; then
    bind '"\e[A": history-search-backward'
    bind '"\e[B": history-search-forward'
fi
