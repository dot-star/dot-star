-- Demo candidate treatments for Claude session-state page dots, each row a live row of made-up sessions drawn by show_space_position.lua itself.
-- Show or hide the panel, reloading this file first:
--   hs -c "package.loaded['show_space_position_demo'] = nil; require('show_space_position_demo'); return showSpacePositionDemo.toggle()"
-- Compare frame rates on your current settings the same way, calling toggleFrameRates() instead.
-- Close it with a click on the panel or Escape.

-- Draw every dot through the live module, which Hammerspoon's config loads at startup, so a row shows exactly what the live dots draw and ticks on its own timer the way they do.
-- Never copy drawing code or dot constants into this file: a copy drifts from the live dots and misleads every look and benchmark taken from the panel.
-- Reach a new drawing need through show_space_position.lua's sample row functions instead, widening them there.
local live = showSpacePosition
if live == nil then
    error('show_space_position.lua must load before show_space_position_demo.lua')
end

local ROW_GAP = 8
local HEADING_HEIGHT = 32
local PANEL_PADDING = 24
-- Stack each row's description under its label, left of the dots, so two columns of full-size rows fit across a laptop screen.
local LABEL_WIDTH = 160
local LABEL_GAP = 16
local COLUMN_GAP = 40
local INTRO_HEIGHT = 40
local FOOTER_HEIGHT = 24
-- Restart the ready ring's ping this often, standing in for a session turning ready, so the ripple shows without waiting on one.
local PING_REPEAT_SECONDS = 4

-- Draw every row in a row of dots, never a column, whatever the live dots are set to, since the panel lays the rows out side by side.
local BASE_SETTINGS = {
    vertical_dots = false,
}

local COLUMNS = {
    {
        { heading = 'Your settings, by the Space you\'re on' },
        { label = 'Busy', description = 'on a busy session\'s Space', focusOn = 1 },
        { label = 'Decision', description = 'on a Space waiting on your decision', focusOn = 3 },
        { label = 'Ready', description = 'on a finished session\'s Space', focusOn = 4 },
        { label = 'No session', description = 'on a Space with no session', focusOn = 6 },
    },
    {
        { heading = 'Alternative settings' },
        { label = 'Blink', description = 'decision ring blinks off and on', settings = { decision_style = 'blink' } },
        { label = 'Nudge', description = 'decision dot hops three times, then rests', settings = { decision_style = 'nudge' } },
        { label = 'Flash', description = 'decision center floods with color and drains', settings = { decision_style = 'flash' } },
        { label = 'Heartbeat', description = 'decision ring beats twice, then rests', settings = { decision_style = 'heartbeat' } },
        { label = 'Center', description = 'white center dot; a ready check turns white', settings = { focus_marker = 'center' } },
        { label = 'Underline', description = 'white line under the Space you\'re on', settings = { focus_marker = 'underline' } },
        { label = 'Frame', description = 'white frame around the Space you\'re on', settings = { focus_marker = 'frame' } },
    },
}

-- Step down through frame rates, to find the slowest that still reads as smooth.
local FRAME_RATE_CHOICES = {
    20,
    15,
    12,
    10,
    5,
}

-- Pair lower frame rates with longer orbits, to keep the spinner's step size small while cutting WindowServer wakeups.
local SLOWER_ORBIT_CHOICES = {
    { framesPerSecond = 10, orbitSeconds = 4 },
    { framesPerSecond = 6, orbitSeconds = 4 },
    { framesPerSecond = 5, orbitSeconds = 4 },
    { framesPerSecond = 4, orbitSeconds = 4 },
}

showSpacePositionDemo = {}

local panel = nil
local shownRows = {}
local escapeHotkey = nil

-- Return the made-up sessions every row shows at `seconds`, left to right, their ages counted back from `openedAt`.
local function sampleSessions(
    openedAt,
    seconds
)
    return {
        { state = 'busy', since = openedAt - 42 },
        { state = 'busy', since = openedAt - 600 },
        { state = 'decision', since = openedAt - 15 },
        { state = 'ready', since = openedAt - 90, pingStartedAt = seconds - (seconds - openedAt) % PING_REPEAT_SECONDS },
        { state = 'pending', since = openedAt },
        { state = 'none' },
    }
end

-- Return a short description of how many degrees a busy arc steps per frame at `framesPerSecond` and `orbitSeconds`.
local function stepDescription(
    framesPerSecond,
    orbitSeconds
)
    local steps = math.floor(framesPerSecond * orbitSeconds + 0.5)
    local degrees = 360 / steps
    return string.format('%.1f°/step (%d steps)', degrees, steps)
end

-- Return the frame-rate and slower-orbit columns, marking the choice the live dots run at, so the mark follows a change to the live rate.
local function frameRateColumns()
    local currentOrbit = live.ORBIT_SECONDS
    local rates = {
        { heading = string.format('Current %gs orbit', currentOrbit) },
    }
    for _, framesPerSecond in ipairs(FRAME_RATE_CHOICES) do
        local description = stepDescription(framesPerSecond, currentOrbit)
        if framesPerSecond == live.FRAMES_PER_SECOND then
            description = 'live now · ' .. description
        end
        rates[#rates + 1] = {
            label = framesPerSecond .. ' fps',
            description = description,
            framesPerSecond = framesPerSecond,
        }
    end
    local orbits = {
        { heading = 'Longer orbits at low fps' },
    }
    for _, choice in ipairs(SLOWER_ORBIT_CHOICES) do
        orbits[#orbits + 1] = {
            label = string.format('%d fps · %gs orbit', choice.framesPerSecond, choice.orbitSeconds),
            description = stepDescription(choice.framesPerSecond, choice.orbitSeconds),
            framesPerSecond = choice.framesPerSecond,
            settings = { orbit_seconds = choice.orbitSeconds },
        }
    end
    return { rates, orbits }
end

-- Return the base settings with the row's own swapped in.
local function rowSettings(row)
    local settings = {}
    for name, value in pairs(BASE_SETTINGS) do
        settings[name] = value
    end
    for name, value in pairs(row.settings or {}) do
        settings[name] = value
    end
    return settings
end

local function text(
    value,
    frame,
    size,
    white
)
    return {
        type = 'text',
        text = value,
        frame = frame,
        textSize = size,
        textColor = { white = white, alpha = 1 },
        textFont = '.AppleSystemUIFont',
    }
end

local function hide()
    for _, shown in ipairs(shownRows) do
        shown.timer:stop()
        live.deleteSampleRow(shown.sampleRow)
    end
    shownRows = {}
    if escapeHotkey then
        escapeHotkey:delete()
        escapeHotkey = nil
    end
    if panel then
        panel:delete()
        panel = nil
    end
end

-- Build a sample row for each row of `columns`, sized for its own settings, before anything is placed.
local function buildRows(columns)
    local built = {}
    for columnIndex, column in ipairs(columns) do
        for _, row in ipairs(column) do
            if row.heading then
                -- Skip a heading, which draws no dots.
            else
                local sampleRow = live.newSampleRow(#sampleSessions(0, 0), row.focusOn or 1)
                local settings = rowSettings(row)
                built[#built + 1] = {
                    row = row,
                    columnIndex = columnIndex,
                    sampleRow = sampleRow,
                    settings = settings,
                    size = live.sampleRowSize(sampleRow, settings),
                    framesPerSecond = row.framesPerSecond or live.FRAMES_PER_SECOND,
                }
            end
        end
    end
    return built
end

-- Return the widest row's width, so every column lines up on it.
local function widestRowWidth(built)
    local widest = 0
    for _, shown in ipairs(built) do
        widest = math.max(widest, shown.size.w)
    end
    return widest
end

local function show(columns)
    local screen = hs.screen.mainScreen()
    local screenFrame = screen:frame()
    local built = buildRows(columns)
    local rowWidth = widestRowWidth(built)
    local columnWidth = LABEL_WIDTH + LABEL_GAP + rowWidth

    -- Walk each column once to place its headings and rows, measuring the tallest column for the panel's height.
    local placements = {}
    local tallest = 0
    local builtIndex = 1
    for columnIndex, column in ipairs(columns) do
        local x = PANEL_PADDING + (columnIndex - 1) * (columnWidth + COLUMN_GAP)
        local y = PANEL_PADDING + INTRO_HEIGHT
        for _, row in ipairs(column) do
            if row.heading then
                placements[#placements + 1] = { heading = row.heading, x = x, y = y }
                y = y + HEADING_HEIGHT
            else
                local shown = built[builtIndex]
                builtIndex = builtIndex + 1
                placements[#placements + 1] = { shown = shown, x = x, y = y }
                y = y + shown.size.h + ROW_GAP
            end
        end
        tallest = math.max(tallest, y - PANEL_PADDING - INTRO_HEIGHT)
    end
    local size = {
        w = 2 * PANEL_PADDING + #columns * columnWidth + (#columns - 1) * COLUMN_GAP,
        h = 2 * PANEL_PADDING + INTRO_HEIGHT + tallest + FOOTER_HEIGHT,
    }
    local origin = {
        x = screenFrame.x + (screenFrame.w - size.w) / 2,
        y = screenFrame.y + (screenFrame.h - size.h) / 2,
    }

    -- Draw the panel once, since only the rows' own canvases change from frame to frame.
    local elements = {
        {
            type = 'rectangle',
            action = 'fill',
            fillColor = { white = 0.13, alpha = 1 },
            roundedRectRadii = { xRadius = 14, yRadius = 14 },
        },
        text(
            'Dots, left to right: home, busy, busy, needs a decision, ready, not known yet, no session. The marked dot is the Space you\'re on.',
            -- Leave room for a second line, since a one-column panel wraps the intro.
            { x = PANEL_PADDING, y = PANEL_PADDING, w = size.w - 2 * PANEL_PADDING, h = 36 },
            13,
            0.75
        ),
    }
    for _, placement in ipairs(placements) do
        if placement.heading then
            elements[#elements + 1] = text(placement.heading, { x = placement.x, y = placement.y + 6, w = columnWidth, h = 22 }, 15, 0.95)
        else
            local shown = placement.shown
            local rowX = placement.x + LABEL_WIDTH + LABEL_GAP
            elements[#elements + 1] = text(shown.row.label, { x = placement.x, y = placement.y, w = LABEL_WIDTH, h = 20 }, 14, 0.9)

            -- Back each row with the black of the title bar and window it sits over live.
            elements[#elements + 1] = {
                type = 'rectangle',
                action = 'fill',
                fillColor = { white = 0, alpha = 1 },
                frame = { x = rowX, y = placement.y, w = shown.size.w, h = shown.size.h },
            }
            elements[#elements + 1] = text(
                shown.row.description,
                { x = placement.x, y = placement.y + 22, w = LABEL_WIDTH, h = shown.size.h - 22 },
                12,
                0.6
            )
            shown.origin = { x = origin.x + rowX, y = origin.y + placement.y }
        end
    end
    elements[#elements + 1] = text(
        'Click or press Escape to close',
        { x = PANEL_PADDING, y = size.h - PANEL_PADDING - 16, w = 400, h = 18 },
        11,
        0.5
    )

    -- Sit the panel a level under the rows' canvases, which share the overlay level with the live dots.
    panel = hs.canvas.new({ x = origin.x, y = origin.y, w = size.w, h = size.h })
    panel:level(hs.canvas.windowLevels.overlay - 1)
    panel:replaceElements(elements)
    panel:canvasMouseEvents(true)
    panel:mouseCallback(function()
        hide()
    end)
    panel:show()

    local openedAt = hs.timer.secondsSinceEpoch()
    for _, shown in ipairs(built) do
        live.placeSampleRow(shown.sampleRow, sampleSessions(openedAt, openedAt), shown.settings, shown.origin)

        -- Tick each row on its own timer at its own rate, reading the clock as it fires, the way the live frame timer draws.
        local function drawFrame()
            local seconds = hs.timer.secondsSinceEpoch()
            live.drawSampleRow(shown.sampleRow, sampleSessions(openedAt, seconds), shown.settings, seconds)
        end
        drawFrame()
        shown.timer = hs.timer.doEvery(1 / shown.framesPerSecond, drawFrame)
        shownRows[#shownRows + 1] = shown
    end
    escapeHotkey = hs.hotkey.bind({}, 'escape', hide)
end

-- Show a panel of `columns`, or hide whichever panel is already up.
local function togglePanel(columns)
    if panel then
        hide()
        return 'hidden'
    end
    show(columns)
    return 'shown'
end

-- Show the treatments panel, or hide it when it's already up.
function showSpacePositionDemo.toggle()
    return togglePanel(COLUMNS)
end

-- Show the frame-rate panel, or hide it when it's already up.
function showSpacePositionDemo.toggleFrameRates()
    return togglePanel(frameRateColumns())
end

-- Hide a panel left up by the copy of this file a reload replaces, so its timers stop drawing.
if previousShowSpacePositionDemoHide then
    previousShowSpacePositionDemoHide()
end
previousShowSpacePositionDemoHide = hide

return showSpacePositionDemo
