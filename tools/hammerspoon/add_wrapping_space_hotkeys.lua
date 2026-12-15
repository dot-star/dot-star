-- Wrap Ctrl+Left/Right around the ends of the Space list: past the last Space lands on the first full-screen Space, before the first lands on the last.
-- Leave every other press to macOS, which keeps its slide animation; only the edge presses go through the slower Mission Control jump.
-- Cycle the front app's windows instead while a desktop Space has focus, the way Cmd+` does.

local screenSpaces = require('screen_spaces')
local spaceTypes = require('space_types')

local function indexOf(spaces, space)
    for index, candidate in ipairs(spaces) do
        if candidate == space then
            return index
        end
    end
    return nil
end

-- Skip past the desktop on a rightward wrap, since the full-screen apps are where the work is; fall back to the first Space when none is full screen.
local function firstFullScreenSpace(spaces)
    for _, space in ipairs(spaces) do
        if hs.spaces.spaceType(space) == 'fullscreen' then
            return space
        end
    end
    return spaces[1]
end

-- Return the focused Space and every Space on its screen, in Mission Control order.
local function focusedScreenSpaces()
    local focused = hs.spaces.focusedSpace()
    local screen = hs.screen.find(hs.spaces.spaceDisplay(focused)) or hs.screen.mainScreen()
    local spaces = screenSpaces.of(screen)
    return focused, spaces
end

-- Return the Space to wrap to, or nil when macOS can move in `direction` on its own.
local function wrapTarget(direction)
    local focused, spaces = focusedScreenSpaces()
    local index = indexOf(spaces, focused)
    if index == nil then
        return nil
    elseif #spaces < 2 then
        return nil
    elseif direction == 'right' and index == #spaces then
        local target = firstFullScreenSpace(spaces)
        if target == focused then
            return nil
        end
        return target
    elseif direction == 'left' and index == 1 then
        return spaces[#spaces]
    end
    return nil
end

local function directionOf(keyCode)
    if keyCode == hs.keycodes.map.left then
        return 'left'
    elseif keyCode == hs.keycodes.map.right then
        return 'right'
    end
    return nil
end

-- Match Ctrl alone; arrow keys also carry the fn flag, so ignore it rather than requiring an exact match.
local function isCtrlOnly(flags)
    if not flags.ctrl then
        return false
    elseif flags.alt or flags.cmd or flags.shift then
        return false
    end
    return true
end

-- Name who sent the press: the hardware keyboard posts with no process, anything else with its process id.
local function describeSender(senderProcessId)
    if senderProcessId == 0 then
        return 'keyboard'
    end
    return 'process ' .. senderProcessId
end

-- Log each Ctrl+Left/Right, so a Space switch from the keyboard leaves a trace a swipe never would.
-- Skip Hammerspoon's own posts, since the hotkey that posted them already logged its press.
local function logPress(event, direction)
    local senderProcessId = event:getProperty(hs.eventtap.event.properties.eventSourceUnixProcessID)
    if senderProcessId == hs.processInfo.processID then
        return
    end
    print('wrappingSpaceHotkeys: Ctrl+' .. direction .. ' from ' .. describeSender(senderProcessId))
end

-- Report whether macOS has a Space to slide to in `direction`, so a press at an end of the list never reads as a dropped switch.
local function hasNeighbor(direction)
    local focused, spaces = focusedScreenSpaces()
    local index = indexOf(spaces, focused)
    if index == nil then
        return false
    elseif direction == 'right' then
        return index < #spaces
    elseif direction == 'left' then
        return index > 1
    end
    return false
end

-- Allow the slide animation time to finish; a Space still unchanged after this means the Dock dropped the switch.
local switchCheckDelaySeconds = 1

-- Log a press macOS should have acted on but didn't, so the next stuck-Dock spell leaves a timestamp in the console.
local function checkSwitchHappened(direction)
    local before = hs.spaces.focusedSpace()
    if wrappingSpaceHotkeysCheckTimer then
        wrappingSpaceHotkeysCheckTimer:stop()
    end

    -- Hold the timer globally: garbage collection drops an unreferenced timer before it fires.
    wrappingSpaceHotkeysCheckTimer = hs.timer.doAfter(switchCheckDelaySeconds, function()
        wrappingSpaceHotkeysCheckTimer = nil
        local after = hs.spaces.focusedSpace()
        if after == before then
            print('wrappingSpaceHotkeys: Ctrl+' .. direction .. ' left Space ' .. before .. ' unchanged; macOS dropped the switch')
        end
    end)
end

-- Post Cmd+` for Right and Cmd+Shift+` for Left, so macOS steps through the front app's windows forward or back.
local function cycleAppWindows(direction)
    local modifiers = {'cmd'}
    if direction == 'left' then
        modifiers = {'cmd', 'shift'}
    end
    hs.eventtap.keyStroke(modifiers, '`', 0)
end

-- Keep the tap global so garbage collection doesn't stop it.
wrappingSpaceHotkeysTap = hs.eventtap.new({hs.eventtap.event.types.keyDown}, function(event)
    local direction = directionOf(event:getKeyCode())
    if direction == nil then
        return false
    elseif not isCtrlOnly(event:getFlags()) then
        return false
    end
    logPress(event, direction)
    if spaceTypes.of(hs.spaces.focusedSpace()) == 'user' then
        print('wrappingSpaceHotkeys: Ctrl+' .. direction .. ' on a desktop cycles app windows')
        cycleAppWindows(direction)
        return true
    end
    local target = wrapTarget(direction)
    if target == nil then
        if hasNeighbor(direction) then
            checkSwitchHappened(direction)
        end
        return false
    end
    print('wrappingSpaceHotkeys: ' .. direction .. ' wraps to Space ' .. target)
    local switched, switchError = hs.spaces.gotoSpace(target)
    if not switched then
        print('wrappingSpaceHotkeys: wrap to Space ' .. target .. ' failed: ' .. tostring(switchError))
    end
    return true
end)
wrappingSpaceHotkeysTap:start()
