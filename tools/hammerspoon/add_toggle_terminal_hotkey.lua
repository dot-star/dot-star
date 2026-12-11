function toggleTerminal()
    hs.osascript.applescript([[
    set targetApplication to application "Terminal"
    if targetApplication is running then

        set terminalFrontMost to false
        tell application "System Events"
            if frontmost of process "Terminal" then
                set terminalFrontMost to true
            end if
        end tell

        tell targetApplication to set terminalTabCount to (count of windows)

        if terminalFrontMost then
            if terminalTabCount = 0 then
                tell application "System Events" to keystroke "t" using command down
            else
                tell application "System Events" to set visible of process "Terminal" to false
            end if
        else
            tell targetApplication to reopen -- un-minimize
            tell targetApplication to activate
            if terminalTabCount = 0 then
                tell application "System Events" to keystroke "t" using command down
            end if
        end if
    else
        tell targetApplication to activate
    end if
    ]])
end

-- Log each toggle to the Hammerspoon console under "toggleGhostty".
local ghosttyLog = hs.logger.new('toggleGhostty', 'info')

require('is_window_closed')

-- Remember the Ghostty windows focused last, newest first, on any Space, so a press returns to the newest one still open.
-- Skip plain activation: it lands on Ghostty's main window, which can sit on another Space.
-- Hold the window objects, not their ids: hs.window.get only finds windows on the Space in view.
recentGhosttyWindows = {}

-- Bound the list: a press only walks past the windows closed or minimized since you used them.
local RECENT_GHOSTTY_WINDOW_LIMIT = 10

-- Describe a window for the log: id, Spaces and title.
local function describeWindow(window)
    if window == nil then
        return 'nil'
    end
    return tostring(window:id()) .. ' spaces=' .. hs.inspect(hs.spaces.windowSpaces(window)) .. ' "' .. tostring(window:title()) .. '"'
end

-- Move a window to the front of the recent list, dropping its older entry.
local function rememberGhosttyWindow(window)
    for index, recentWindow in ipairs(recentGhosttyWindows) do
        if recentWindow:id() == window:id() then
            table.remove(recentGhosttyWindows, index)
            break
        end
    end
    table.insert(recentGhosttyWindows, 1, window)
    if #recentGhosttyWindows > RECENT_GHOSTTY_WINDOW_LIMIT then
        table.remove(recentGhosttyWindows)
    end
end

-- Record the window Ghostty had focused at the moment it loses focus, which is the one you left.
-- Skip hs.window.filter's focus events: they miss switches between full-screen Spaces.
-- Keep the watcher global so garbage collection doesn't stop it.
ghosttyDeactivationWatcher = hs.application.watcher.new(function(name, event, app)
    if event ~= hs.application.watcher.deactivated then
        return
    elseif app:bundleID() ~= 'com.mitchellh.ghostty' then
        return
    end
    local window = app:focusedWindow()
    if window == nil then
        ghosttyLog.i('Ghostty lost focus with no focused window; kept ' .. #recentGhosttyWindows .. ' recent windows')
        return
    end
    rememberGhosttyWindow(window)
    ghosttyLog.i('Ghostty lost focus, remembered window ' .. describeWindow(window))
end)
ghosttyDeactivationWatcher:start()

-- Log where focus ended up once the Space switch has had time to settle.
-- Hold the timer globally: garbage collection drops an unreferenced timer before it fires.
local function logLanding(label)
    ghosttyLandingTimer = hs.timer.doAfter(1.5, function()
        ghosttyLog.i(label .. ': landed on Space ' .. tostring(hs.spaces.focusedSpace()) .. ', focused window ' .. describeWindow(hs.window.focusedWindow()))
    end)
end

-- Return the newest remembered Ghostty window still open and not minimized, forgetting closed ones on the way.
-- Skip a minimized window rather than restoring it: minimizing parks a session on purpose.
local function findRecentGhosttyWindow()
    local index = 1
    while index <= #recentGhosttyWindows do
        local window = recentGhosttyWindows[index]
        if isWindowClosed(window) then
            ghosttyLog.i('forgot closed window ' .. tostring(window:id()))
            table.remove(recentGhosttyWindows, index)
        elseif window:isMinimized() then
            ghosttyLog.i('skipped minimized window ' .. describeWindow(window))
            index = index + 1
        else
            return window
        end
    end
    return nil
end

-- Focus the newest open Ghostty window when Ghostty isn't frontmost, returning whether it did.
local function focusRecentGhosttyWindow()
    local app = hs.application.get('com.mitchellh.ghostty')
    ghosttyLog.i('press on Space ' .. tostring(hs.spaces.focusedSpace()) .. ', ' .. #recentGhosttyWindows .. ' recent windows')
    if app == nil then
        ghosttyLog.i('fallback: Ghostty not running')
        return false
    elseif app:isFrontmost() then
        ghosttyLog.i('fallback: Ghostty frontmost')
        return false
    end
    local window = findRecentGhosttyWindow()
    if window == nil then
        ghosttyLog.i('fallback: no open remembered window')
        return false
    end
    app:unhide()

    -- Focus the held window, as the page dots do: it slides to the window's Space, where gotoSpace sticks in Mission Control.
    ghosttyLog.i('focusing window ' .. describeWindow(window))
    window:focus()
    logLanding('remembered window')
    return true
end

-- Open a new Ghostty window, leaving minimized ones parked.
local function openGhosttyWindow(app)
    app:unhide()
    app:activate()
    app:selectMenuItem({'File', 'New Window'})
    ghosttyLog.i('opened new Ghostty window')
    logLanding('new window')
end

function toggleGhostty()
    if focusRecentGhosttyWindow() then
        return
    end
    local app = hs.application.get('com.mitchellh.ghostty')
    if app == nil then
        -- Let the AppleScript below launch Ghostty.
    elseif app:isFrontmost() then
        -- Let the AppleScript below hide Ghostty.
    else
        openGhosttyWindow(app)
        return
    end
    -- Return the branch taken so the console shows what each press did.
    local ok, result, descriptor = hs.osascript.applescript([[
    set targetApplication to application "Ghostty"
    if targetApplication is running then

        set ghosttyFrontMost to false
        tell application "System Events"
            if frontmost of process "Ghostty" then
                set ghosttyFrontMost to true
            end if
            set ghosttyHidden to not (visible of process "Ghostty")
        end tell

        set ghosttyState to "frontmost=" & ghosttyFrontMost & " hidden=" & ghosttyHidden & ": "

        if ghosttyFrontMost then

            -- TODO: Open a window instead of hiding when frontmost Ghostty has none (hiding an empty
            -- Ghostty makes the first press look dead; needs a window check that sees other Spaces).

            tell application "System Events" to set visible of process "Ghostty" to false
            return ghosttyState & "hid frontmost Ghostty"
        else
            -- Leave opening a window to reopen rather than counting windows
            -- first: System Events sees none on other Spaces or when hidden.
            tell targetApplication to reopen -- un-minimize, or open a window if none
            tell targetApplication to activate
            return ghosttyState & "reopened and activated Ghostty"
        end if
    else
        tell targetApplication to activate
        return "not running: launched Ghostty"
    end if
    ]])
    if ok then
        ghosttyLog.i(result)
        logLanding('AppleScript')
    else
        ghosttyLog.e('AppleScript failed: ' .. hs.inspect(descriptor))
    end
end

-- Bind the terminal hotkeys to one of:
--   toggleGhostty
--   toggleTerminal
hs.hotkey.bind({'option'}, 'i', toggleGhostty)
hs.hotkey.bind({}, 'F18', toggleGhostty)
