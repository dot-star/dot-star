-- Stand in for Hammerspoon's `hs` with a clock the tests move by hand, so show_hands_off_notice_test.py can run the countdown without a running Hammerspoon.
-- Offer each test's steps the globals below to pass time, touch the keyboard and report the notice.

local now = 0
local lastInputAt = -1000
local timers = {}
local shownPill

local function newTimer(
    interval,
    repeats,
    callback
)
    local timer = {
        callback = callback,
        dueAt = now + interval,
        interval = interval,
        repeats = repeats,
        running = true,
    }
    function timer:stop()
        self.running = false
    end
    table.insert(timers, timer)
    return timer
end

hs = {
    canvas = {
        new = function()
            local pill = {}
            function pill:level() end
            function pill:behavior() end
            function pill:show()
                shownPill = self
            end
            function pill:delete()
                if shownPill == self then
                    shownPill = nil
                end
            end
            return pill
        end,
        windowLevels = { overlay = 0 },
    },
    host = {
        idleTime = function()
            return now - lastInputAt
        end,
    },
    screen = {
        mainScreen = function()
            return {
                frame = function()
                    return { x = 0, y = 0, w = 1000, h = 800 }
                end,
            }
        end,
    },
    timer = {
        doAfter = function(interval, callback)
            return newTimer(interval, false, callback)
        end,
        doEvery = function(interval, callback)
            return newTimer(interval, true, callback)
        end,
        secondsSinceEpoch = function()
            return now
        end,
    },
}

function pressKey()
    lastInputAt = now
end

-- Pass time in small steps, firing each timer as it comes due.
function passSeconds(seconds)
    for _ = 1, math.floor(seconds * 10 + 0.5) do
        now = now + 0.1
        for _, timer in ipairs(timers) do
            if timer.running and now >= timer.dueAt then
                timer.dueAt = timer.dueAt + timer.interval
                timer.running = timer.repeats
                timer.callback()
            end
        end
    end
end

function reportNotice(notice)
    local title = 'nothing shown'
    if shownPill ~= nil then
        title = shownPill[2].text
    end
    print(notice.state() .. ': ' .. title)
end
