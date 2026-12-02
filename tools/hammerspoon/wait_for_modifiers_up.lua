-- Run a hotkey's action once every modifier is up: gotoSpace drives Mission Control, which stalls open while the hotkey's Option is still held.

-- Give up waiting on a modifier still held this long, and run anyway.
local MODIFIER_WAIT_SECONDS = 1
local MODIFIER_POLL_SECONDS = 0.02

waitForModifiersUp = {}

local function anyModifierDown()
    local modifiers = hs.eventtap.checkKeyboardModifiers()
    for _, name in ipairs({'alt', 'cmd', 'ctrl', 'fn', 'shift'}) do
        if modifiers[name] then
            return true
        end
    end
    return false
end

-- Call `action(timedOut)` once no modifier is held, returning the polling timer.
-- Hold the returned timer globally: garbage collection drops an unreferenced timer before it fires.
function waitForModifiersUp.run(action)
    local deadline = hs.timer.secondsSinceEpoch() + MODIFIER_WAIT_SECONDS
    local timer = nil
    timer = hs.timer.doEvery(MODIFIER_POLL_SECONDS, function()
        local timedOut = hs.timer.secondsSinceEpoch() > deadline
        if anyModifierDown() and not timedOut then
            return
        end
        timer:stop()
        action(timedOut)
    end)
    return timer
end
