# Read the folder the claude hooks write session records and logs to from
# claude_state_dir.txt, the one file Python and Hammerspoon read too, so the
# three sides can't drift apart. Source this; don't execute it.
claude_state_dir="$(<"$(dirname -- "${BASH_SOURCE[0]}")/claude_state_dir.txt")"

# Expand a leading ~ the way Python's expanduser and the Lua module do.
claude_state_dir="${claude_state_dir/#\~/${HOME}}"
