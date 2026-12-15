-- Follow a closing full-screen Space to the session showing the green check you were on last, else the next full-screen app, rather than the desktop macOS falls back to.
-- Call `onClose` from the shell just before the window closes, passing the terminal's bundle id and the closing session's window id (nil when there is none to compare against):
--   hs -c "require('follow_closed_full_screen_space'); return followClosedFullScreenSpace.onClose('com.mitchellh.ghostty', 12345)"
-- Call `now` instead to go right away, once the window is sure to close.
-- Pass a third argument naming the caller (nil when there is none) to tag each log line with it.

-- Give up on a Space still open this long after `onClose`, so a window that never closed can't yank focus later.
local GIVE_UP_SECONDS = 60
-- Poll often enough that the hop follows the close before the desktop gets used.
local POLL_SECONDS = 0.2
-- Share the folder the claude hooks log to, so one `tail -f` covers every window step.
local LOG_DIR = require('claude_state_dir')
local screenSpaces = require('screen_spaces')
local LOG_FILE = LOG_DIR .. '/follow_closed_full_screen_space.log'
-- Apply each number's default until it's set; a saved value wins after that.
local DEFAULT_NUMBERS = {
    -- Keep the received pill up long enough to register across the Space switch, short enough not to linger on the next session.
    received_seconds = 0.8,
    received_fade_seconds = 1.2,
}
local SETTINGS_PREFIX = 'follow_closed_full_screen_space.'
local RECEIVED_SIZE = { w = 220, h = 56 }

require('remember_focused_windows')
require('show_space_position')

followClosedFullScreenSpace = {}

-- Append a timestamped line to the log and echo it to the Hammerspoon console.
local function log(message)
    print('followClosedFullScreenSpace: ' .. message)
    hs.fs.mkdir(LOG_DIR)
    local handle = io.open(LOG_FILE, 'a')
    if handle == nil then
        return
    end
    handle:write(os.date('%Y-%m-%d %H:%M:%S') .. ' ' .. message .. '\n')
    handle:close()
end

local function numberOf(name)
    local value = hs.settings.get(SETTINGS_PREFIX .. name)
    if type(value) ~= 'number' then
        return DEFAULT_NUMBERS[name]
    end
    return value
end

local function sortedKeys(map)
    local names = {}
    for name in pairs(map) do
        names[#names + 1] = name
    end
    table.sort(names)
    return names
end

-- Set a number, or report every one's current value when called with no name.
function followClosedFullScreenSpace.set(name, value)
    if name == nil then
        local lines = {}
        for _, number in ipairs(sortedKeys(DEFAULT_NUMBERS)) do
            lines[#lines + 1] = number .. ' ' .. numberOf(number)
        end
        return table.concat(lines, '\n')
    elseif DEFAULT_NUMBERS[name] == nil then
        return 'unknown setting: ' .. name .. ' (expected one of: ' .. table.concat(sortedKeys(DEFAULT_NUMBERS), ', ') .. ')'
    elseif type(value) ~= 'number' then
        return name .. ' takes a number of seconds, not ' .. tostring(value)
    elseif value < 0 then
        return name .. ' takes a number of seconds, not ' .. tostring(value)
    end

    hs.settings.set(SETTINGS_PREFIX .. name, value)
    return name .. ' ' .. value
end

-- Flash a pill on the focused screen the moment a hop is asked for, so a slow lookup after it never reads as a missed keypress.
-- Join every Space so the pill rides along with the switch instead of staying behind on the closing one.
local function showReceived()
    if followClosedFullScreenSpace.receivedTimer then
        followClosedFullScreenSpace.receivedTimer:stop()
    end
    if followClosedFullScreenSpace.received then
        followClosedFullScreenSpace.received:delete()
    end

    local screenFrame = hs.screen.mainScreen():frame()
    local pill = hs.canvas.new({
        x = screenFrame.x + (screenFrame.w - RECEIVED_SIZE.w) / 2,
        y = screenFrame.y + (screenFrame.h - RECEIVED_SIZE.h) / 2,
        w = RECEIVED_SIZE.w,
        h = RECEIVED_SIZE.h,
    })
    pill:level(hs.canvas.windowLevels.overlay)
    pill:behavior({ 'canJoinAllSpaces', 'stationary' })
    pill:appendElements({
        type = 'rectangle',
        action = 'strokeAndFill',
        -- Fill with a saturated color and outline it, so the pill reads on a black terminal and a white page alike.
        fillColor = { red = 0.15, green = 0.45, blue = 0.95, alpha = 0.95 },
        strokeColor = { white = 1, alpha = 0.9 },
        strokeWidth = 2,
        roundedRectRadii = { xRadius = RECEIVED_SIZE.h / 2, yRadius = RECEIVED_SIZE.h / 2 },
    }, {
        type = 'text',
        text = '→ next session',
        textColor = { white = 1 },
        textSize = 22,
        textAlignment = 'center',
        frame = { x = 0, y = '22%', w = '100%', h = '100%' },
    })
    pill:show()
    -- Hold the canvas and its timer in the global table: garbage collection drops an unreferenced timer before it fires, stranding the pill.
    followClosedFullScreenSpace.received = pill
    followClosedFullScreenSpace.receivedTimer = hs.timer.doAfter(numberOf('received_seconds'), function()
        pill:delete(numberOf('received_fade_seconds'))
        followClosedFullScreenSpace.received = nil
        followClosedFullScreenSpace.receivedTimer = nil
    end)
end

local function spaceExists(space)
    for _, spaces in pairs(hs.spaces.allSpaces() or {}) do
        for _, candidate in ipairs(spaces) do
            if candidate == space then
                return true
            end
        end
    end
    return false
end

local function indexOf(spaces, space)
    for index, candidate in ipairs(spaces) do
        if candidate == space then
            return index
        end
    end
    return nil
end

-- Switch to `target`, focusing its ready session's window when there is one so that session's tab lands in front.
function followClosedFullScreenSpace.goTo(target, windowId)
    local window = nil
    if windowId ~= nil then
        window = rememberedWindows.find(windowId)
    end
    if window ~= nil then
        window:focus()
    else
        log('goTo: no reachable window ' .. tostring(windowId) .. ' for Space ' .. target .. ', going through Mission Control')
        hs.spaces.gotoSpace(target)
    end
end

local function cancelWait()
    if followClosedFullScreenSpace.timer then
        followClosedFullScreenSpace.timer:stop()
        followClosedFullScreenSpace.timer = nil
    end
end

-- Log the focused window against the closing session's, returning why to skip once focus has moved on to another window, else nil.
-- Run it before anything with a visible effect, so a session closing in the background can't touch the window you're in.
local function focusMovedOn(label, closingWindowId)
    local window = hs.window.focusedWindow()
    if window == nil then
        return nil
    elseif closingWindowId == nil then
        log(label .. ': focused window ' .. tostring(window:id()) .. ' has no closing window to compare against')
        return nil
    elseif window:id() == closingWindowId then
        log(label .. ': focused window ' .. window:id() .. ' matches closing session window ' .. closingWindowId)
        return nil
    end

    return 'focused window ' .. tostring(window:id()) .. ' no longer matches closing session window ' .. closingWindowId .. '; skipped'
end

-- Count `window`'s tabs by asking the app about its front window, trusting the answer only when that window's title is `window`'s.
-- Ask the app first: Ghostty exposes no accessibility tab group, so `tabCount()` reads 0 for every Ghostty window.
local function tabCountOf(window, bundleId)
    local ok, answer = hs.osascript.applescript('tell application id "' .. bundleId .. '" to return {name of front window, count tabs of front window}')
    if not ok or type(answer) ~= 'table' then
        log('tab count: ' .. bundleId .. ' could not answer; using the accessibility tab count')
        return window:tabCount()
    elseif answer[1] ~= window:title() then
        log('tab count: front window ' .. string.format('%q', tostring(answer[1])) .. ' is not window ' .. tostring(window:id()) .. ' ' .. string.format('%q', window:title() or '') .. '; using the accessibility tab count')
        return window:tabCount()
    end
    return answer[2]
end

-- Return the focused Space, the Space to follow it to, the target's ready window (nil when it has none) and how the target was picked; a skip returns nil for each and why.
local function closingAndTarget(bundleId)
    local window = hs.window.focusedWindow()
    local closing = hs.spaces.focusedSpace()
    if window == nil then
        return nil, nil, nil, nil, 'skipped: no focused window'
    elseif window:application():bundleID() ~= bundleId then
        return nil, nil, nil, nil, 'skipped: focused window belongs to another app (' .. tostring(window:application():bundleID()) .. ')'
    elseif hs.spaces.spaceType(closing) ~= 'fullscreen' then
        return nil, nil, nil, nil, 'skipped: focused Space ' .. tostring(closing) .. ' is ' .. tostring(hs.spaces.spaceType(closing)) .. ', not full screen'
    -- Stay put when the window has sibling tabs: closing one keeps the Space open and the terminal lands on the next tab itself.
    elseif tabCountOf(window, bundleId) > 1 then
        return nil, nil, nil, nil, 'skipped: focused window has other tabs, so closing one leaves its Space open'
    end

    local screen = hs.screen.find(hs.spaces.spaceDisplay(closing)) or hs.screen.mainScreen()
    local spaces = screenSpaces.of(screen)
    local index = indexOf(spaces, closing)
    if index == nil then
        return nil, nil, nil, nil, 'skipped: focused Space ' .. tostring(closing) .. ' not found on its screen'
    end

    local next = showSpacePosition.hopOrder(spaces, closing)[1]
    if next == nil then
        return nil, nil, nil, nil, 'skipped: no other session or full-screen Space beside ' .. tostring(closing) .. ' (position ' .. index .. ' of ' .. #spaces .. ')'
    end
    return closing, next.space, next.windowId, next.pickedBy, nil
end

-- Name the call in the log: its mode and bundle id, tagged with the caller the shell passed so a hop the log can't place says where it came from.
local function labelFor(mode, bundleId, caller)
    if caller == nil then
        return mode .. ' ' .. bundleId
    end
    return mode .. ' ' .. bundleId .. ' [' .. caller .. ']'
end

-- Hop once the focused Space closes, when it holds a full-screen window of `bundleId` that is still `closingWindowId`; return what happened for the log.
function followClosedFullScreenSpace.onClose(bundleId, closingWindowId, caller)
    local label = labelFor('on-close', bundleId, caller)
    local movedOn = focusMovedOn(label, closingWindowId)
    if movedOn then
        log(label .. ': ' .. movedOn)
        return movedOn
    end

    cancelWait()

    local closing, target, windowId, pickedBy, skipped = closingAndTarget(bundleId)
    if skipped then
        log(label .. ': ' .. skipped)
        return skipped
    end

    local deadline = hs.timer.secondsSinceEpoch() + GIVE_UP_SECONDS
    -- Hold the timer in the global table so garbage collection can't stop it.
    followClosedFullScreenSpace.timer = hs.timer.doEvery(POLL_SECONDS, function()
        if hs.timer.secondsSinceEpoch() > deadline then
            cancelWait()
            log(label .. ': gave up, Space ' .. closing .. ' still open after ' .. GIVE_UP_SECONDS .. 's')
        elseif spaceExists(closing) then
            return
        else
            cancelWait()
            if spaceExists(target) then
                log(label .. ': Space ' .. closing .. ' closed, following to ' .. target .. ' (' .. pickedBy .. ')')
                followClosedFullScreenSpace.goTo(target, windowId)
            else
                log(label .. ': Space ' .. closing .. ' closed, but target ' .. target .. ' is gone too')
            end
        end
    end)
    log(label .. ': waiting, Space ' .. closing .. ' -> ' .. target .. ' (' .. pickedBy .. ')')
    return 'waiting'
end

-- Go now to the Space `onClose` would follow to, for a window known to be closing that is still `closingWindowId`; return what happened for the log.
function followClosedFullScreenSpace.now(bundleId, closingWindowId, caller)
    local label = labelFor('now', bundleId, caller)
    local movedOn = focusMovedOn(label, closingWindowId)
    if movedOn then
        log(label .. ': ' .. movedOn)
        return movedOn
    end

    showReceived()
    cancelWait()

    local closing, target, windowId, pickedBy, skipped = closingAndTarget(bundleId)
    if skipped then
        log(label .. ': ' .. skipped)
        return skipped
    end

    log(label .. ': Space ' .. closing .. ' -> ' .. target .. ' (' .. pickedBy .. ')')
    followClosedFullScreenSpace.goTo(target, windowId)
    return 'moved'
end
