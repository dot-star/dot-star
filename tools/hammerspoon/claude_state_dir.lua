-- Read the folder the claude hooks write session records and logs to from claude_state_dir.txt, the one file Python and the shell read too, so the three sides can't drift apart.
-- Find that file from this module's own folder, without hardcoding where dot-star is installed.
local moduleDirectory = debug.getinfo(1, 'S').source:match('^@(.*)/[^/]*$')
local handle = assert(io.open(moduleDirectory .. '/../../ai/files/Users/user/.claude/hooks/claude_state_dir.txt', 'r'))
local stateDir = handle:read('l')
handle:close()

-- Expand a leading ~ the way Python's expanduser and the shell include do.
return (stateDir:gsub('^~', os.getenv('HOME')))
