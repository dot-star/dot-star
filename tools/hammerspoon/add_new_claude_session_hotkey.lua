-- Open a new Ghostty window and type a command into its shell, so a failed launch
-- leaves its message at a prompt rather than closing the window.
-- Type cl (claude_run) rather than bare claude, so a clean finish or an x close still shuts the window.
-- Set new_claude_session_input in init.lua above the dot-star bootstrap block to type a different command.
new_claude_session_input = new_claude_session_input or 'cl'

-- Return the ids of Ghostty's current windows, so the new window can be told apart from them.
local function ghosttyWindowIds()
    local ids = {}
    local app = hs.application.get('Ghostty')
    if app == nil then
        return ids
    end
    for _, window in ipairs(app:allWindows()) do
        ids[window:id()] = true
    end
    return ids
end

-- Return the first Ghostty window missing from existingIds, or nil until one appears.
local function newGhosttyWindow(existingIds)
    local app = hs.application.get('Ghostty')
    if app == nil then
        return nil
    end
    for _, window in ipairs(app:allWindows()) do
        if not existingIds[window:id()] then
            return window
        end
    end
    return nil
end

-- Hold each timer until it fires, since Hammerspoon can garbage-collect a waiting one nothing refers to.
local waitingTimers = {}

-- Put the new window in full screen once it exists. Ghostty's AppleScript has no full-screen setting, and its config one would cover every window.
local function makeNewGhosttyWindowFullScreen(existingIds)
    -- Give up after a few seconds so a failed launch doesn't leave the timer polling forever.
    local deadline = hs.timer.secondsSinceEpoch() + 5
    local newWindow = nil
    local timer = nil
    timer = hs.timer.waitUntil(
        function()
            newWindow = newGhosttyWindow(existingIds)
            if newWindow ~= nil then
                return true
            elseif hs.timer.secondsSinceEpoch() > deadline then
                return true
            else
                return false
            end
        end,
        function()
            waitingTimers[timer] = nil
            if newWindow == nil then
                print('newClaudeSession: no new Ghostty window appeared')
            else
                newWindow:setFullScreen(true)
            end
        end,
        0.05
    )
    waitingTimers[timer] = true
end

-- Put the next Ghostty window to open in full screen when the parent window is, for a caller that opens the window itself (fork_session_window.inc.sh, through `hs -c`).
-- Fall back to full screen when the parent window is nil or out of reach, since its state is unknown then.
-- Call it before opening the window: the window ids it notes now are what tell the new window apart.
function matchNextGhosttyWindowFullScreen(parentWindowId)
    local existingIds = ghosttyWindowIds()
    local parentWindow = nil

    if parentWindowId ~= nil then
        parentWindow = rememberedWindows.find(parentWindowId)
    end

    if parentWindow == nil then
        print('matchNextGhosttyWindowFullScreen: no reachable parent window ' .. tostring(parentWindowId) .. '; going full screen')
        makeNewGhosttyWindowFullScreen(existingIds)
    elseif parentWindow:isFullScreen() then
        makeNewGhosttyWindowFullScreen(existingIds)
    else
        print('matchNextGhosttyWindowFullScreen: parent window ' .. parentWindowId .. ' is windowed; leaving the new window windowed')
    end
end

-- Open a Ghostty window typing options.input into its shell, so each caller picks the command that starts its session.
function openClaudeWindow(options)
    local existingIds = ghosttyWindowIds()
    hs.osascript.applescript([[
    tell application "Ghostty"
        set surfaceConfiguration to new surface configuration
        set initial input of surfaceConfiguration to "]] .. options.input .. [[" & linefeed
        -- Clear the child-session marker so the window starts a top-level Claude session
        -- even when Ghostty itself was launched from inside one.
        set environment variables of surfaceConfiguration to {"CLAUDE_CODE_CHILD_SESSION="}
        new window with configuration surfaceConfiguration
        activate
    end tell
    ]])
    if options.fullScreen then
        makeNewGhosttyWindowFullScreen(existingIds)
    end
end

-- Take options as a table so each call site names fullScreen rather than passing a bare boolean.
function newClaudeSession(options)
    return function()
        print('newClaudeSession')
        openClaudeWindow({input = new_claude_session_input, fullScreen = options.fullScreen})
    end
end
hs.hotkey.bind({'option'}, 'd', newClaudeSession({fullScreen = true}))
hs.hotkey.bind({'option', 'shift'}, 'd', newClaudeSession({fullScreen = false}))

-- Drop the characters that would end the shell's single quotes or the AppleScript string the prompt rides in.
local function promptSafe(text)
    return (text:gsub('[\'"\\%c]', ''))
end

-- Describe the focused window, so the session knows where focus landed after the switch.
local function focusedWindowDescription()
    local window = hs.window.focusedWindow()
    if window == nil then
        return 'no focused window'
    end
    return promptSafe(window:application():name()) .. ' window ' .. window:id() .. ' titled ' .. promptSafe(window:title())
end

-- Start a session that investigates an unasked-for focus switch, noting focus before the new window steals it.
local function investigateFocusSwitch()
    print('investigateFocusSwitch')
    local prompt = 'I was just switched away from a tab, Claude session or terminal session I was working in, without asking for it. Investigate what happened. '
        .. 'When I pressed the hotkey at ' .. os.date('%Y-%m-%d %H:%M:%S') .. ', focus was on ' .. focusedWindowDescription()
        .. ' on Space ' .. tostring(hs.spaces.focusedSpace()) .. '. '
        .. 'Start with window_focus_changes.log beside the other logs in ' .. require('claude_state_dir') .. '/, then the Hammerspoon console.'
    openClaudeWindow({
        input = "cd ~/.dot-star && cl --obj 'investigate focus switch' '" .. prompt .. "'",
        fullScreen = true,
    })
end
hs.hotkey.bind({'option'}, 'e', investigateFocusSwitch)
