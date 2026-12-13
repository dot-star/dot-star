-- Log every removal of a Claude session's window record, with the processes running at that moment, so a page dot gone gray traces back to whatever deleted the record.
-- Read it beside the other logs in the same folder:
--   tail -f ~/.cache/claude-state-hook/session_window_record_removals.log

-- Share the folder the claude hooks log to and write their records to.
local STATE_DIR = require('claude_state_dir')
local LOG_FILE = STATE_DIR .. '/session_window_record_removals.log'
-- Cut each process line here, since a claude command line runs to kilobytes and only its start names the process.
local PROCESS_LINE_CHARACTERS = 200

-- Append a timestamped line to the log.
local function log(message)
    hs.fs.mkdir(STATE_DIR)
    local handle = io.open(LOG_FILE, 'a')
    if handle == nil then
        return
    end
    handle:write(os.date('%Y-%m-%d %H:%M:%S') .. ' ' .. message .. '\n')
    handle:close()
end

-- Return the user's processes, each line cut to a readable width.
local function processSnapshot()
    local output = hs.execute('ps -U "$(id -u)" -o pid,ppid,etime,command | cut -c1-' .. PROCESS_LINE_CHARACTERS)
    return output or '(ps failed)'
end

-- Log one changed window record that no longer exists; FSEvents coalesces flags, so the file's absence is the reliable signal.
local function logIfRemoved(path)
    local statePath = path:gsub('%.window$', '.state')
    if hs.fs.attributes(path) ~= nil then
        return
    elseif hs.fs.attributes(statePath) == nil then
        -- Skip the snapshot when the state record went too: a session end removes both, and the hook logs that.
        log('removed ' .. path .. ' along with its state record')
        return
    end
    log('removed ' .. path .. ' while its state record stayed; processes running now:\n' .. processSnapshot())
end

-- Check each changed path that names a window record.
local function logRemovedWindowRecords(paths)
    for _, path in ipairs(paths) do
        if path:match('%.window$') ~= nil then
            logIfRemoved(path)
        end
    end
end

hs.fs.mkdir(STATE_DIR)
-- Keep the watcher in a global so garbage collection can't stop it.
sessionWindowRecordRemovalsWatcher = hs.pathwatcher.new(STATE_DIR, logRemovedWindowRecords):start()
