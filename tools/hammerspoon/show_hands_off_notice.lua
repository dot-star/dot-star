-- Count down in the middle of the screen before a live test that typing or clicking would spoil, then clear the screen so the test's screenshots stay clean.
-- Call it through ai/claude/show_hands_off_notice.sh, which waits for the countdown to end.

local COUNT_SECONDS = 3
-- Give up on a user who never stops typing, so the waiting script can report it instead of hanging.
local GIVE_UP_SECONDS = 30
local TICK_SECONDS = 0.2
-- Keep the all-clear up long enough to catch from the corner of an eye, short enough not to cover the work it hands back.
local FINISH_SECONDS = 1.2
local FINISH_FADE_SECONDS = 0.6
local PILL_SIZE = { w = 560, h = 120 }
local HANDS_OFF_COLOR = { red = 0.8, green = 0.2, blue = 0.15, alpha = 1 }
local GOOD_TO_GO_COLOR = { red = 0.1, green = 0.55, blue = 0.25, alpha = 1 }

-- Hold the canvas and timer in the returned table: garbage collection drops an unreferenced timer before it fires, stranding the pill.
local handsOffNotice = {
    current = 'idle',
    pill = nil,
    timer = nil,
}

local function clear()
    if handsOffNotice.timer ~= nil then
        handsOffNotice.timer:stop()
        handsOffNotice.timer = nil
    end
    if handsOffNotice.pill ~= nil then
        handsOffNotice.pill:delete()
        handsOffNotice.pill = nil
    end
end

-- Join every Space, so the pill stays in view when the user switches Spaces during the countdown.
local function showPill(
    title,
    detail,
    color
)
    local screenFrame = hs.screen.mainScreen():frame()
    local pill = hs.canvas.new({
        x = screenFrame.x + (screenFrame.w - PILL_SIZE.w) / 2,
        y = screenFrame.y + (screenFrame.h - PILL_SIZE.h) / 2,
        w = PILL_SIZE.w,
        h = PILL_SIZE.h,
    })
    pill:level(hs.canvas.windowLevels.overlay)
    pill:behavior({
        'canJoinAllSpaces',
        'stationary',
    })
    pill[1] = {
        type = 'rectangle',
        action = 'strokeAndFill',
        fillColor = color,
        strokeColor = { white = 1, alpha = 0.9 },
        strokeWidth = 2,
        roundedRectRadii = { xRadius = 28, yRadius = 28 },
    }
    pill[2] = {
        type = 'text',
        text = title,
        textColor = { white = 1 },
        textSize = 36,
        textAlignment = 'center',
        frame = { x = 0, y = 16, w = PILL_SIZE.w, h = 50 },
    }
    pill[3] = {
        type = 'text',
        text = detail,
        textColor = { white = 1 },
        textSize = 18,
        textAlignment = 'center',
        textLineBreak = 'truncateTail',
        frame = { x = 24, y = 72, w = PILL_SIZE.w - 48, h = 28 },
    }
    pill:show()
    handsOffNotice.pill = pill
end

local function countdownTitle(remaining)
    return '✋ Hands off in ' .. remaining
end

-- Start the countdown, naming in `reason` what the test watches.
-- Restart the count at every keypress, click or pointer move, so it only ends once the user has let go.
function handsOffNotice.start(reason)
    clear()
    handsOffNotice.current = 'counting'
    showPill(countdownTitle(COUNT_SECONDS), reason, HANDS_OFF_COLOR)

    local startedAt = hs.timer.secondsSinceEpoch()
    handsOffNotice.timer = hs.timer.doEvery(TICK_SECONDS, function()
        -- Report the end a tick after deleting the pill, so the screen has redrawn without it before a screenshot.
        if handsOffNotice.pill == nil then
            clear()
            handsOffNotice.current = 'clear'
            return
        end

        local elapsed = hs.timer.secondsSinceEpoch() - startedAt
        local quiet = math.min(elapsed, hs.host.idleTime())
        if quiet >= COUNT_SECONDS then
            handsOffNotice.pill:delete()
            handsOffNotice.pill = nil
        elseif elapsed >= GIVE_UP_SECONDS then
            clear()
            handsOffNotice.current = 'still in use'
        else
            handsOffNotice.pill[2].text = countdownTitle(math.ceil(COUNT_SECONDS - quiet))
        end
    end)
end

-- Return "counting", "clear" once the test may start, "still in use" after giving up or "idle" when no countdown ran.
function handsOffNotice.state()
    return handsOffNotice.current
end

-- Flash the all-clear once the test is over.
function handsOffNotice.finish()
    clear()
    handsOffNotice.current = 'idle'
    showPill('🤘 Good to go again', 'Type and click freely', GOOD_TO_GO_COLOR)

    handsOffNotice.timer = hs.timer.doAfter(FINISH_SECONDS, function()
        handsOffNotice.pill:delete(FINISH_FADE_SECONDS)
        handsOffNotice.pill = nil
        handsOffNotice.timer = nil
    end)
end

return handsOffNotice
