-- Animate a row of sessions through show_space_position.lua's own drawing code, so a CPU measurement taken while it runs matches what a live row costs.
-- Never copy drawing code or dot constants into this file: a copy drifts from the live dots and measures something they don't do.
-- Reach a new need through show_space_position.lua's sample row functions instead, widening them there; show_space_position_test.py checks both.
-- Draw the row on the canvas the live dots use, or hand it to show_space_position_webview.lua to weigh a webview against it.
-- Measure with show_space_position_benchmark.sh, which starts and stops it; or by hand:
--   hs -c "require('show_space_position_benchmark').start(12, { 'busy', 'busy', 'ready' }, 'canvas')"
--   hs -c "require('show_space_position_benchmark').stop()"

local live = showSpacePosition
if live == nil then
    error('show_space_position.lua must load before show_space_position_benchmark.lua')
end

-- Draw every row in a row of dots, never a column, whatever the live dots are set to.
local SAMPLE_SETTINGS = {
    vertical_dots = false,
}
-- Inset the row from the screen's bottom left corner, clear of the live rows along the top.
local SCREEN_INSET = 40

local webviewRow = require('show_space_position_webview')

showSpacePositionBenchmark = showSpacePositionBenchmark or {}

function showSpacePositionBenchmark.stop()
    if showSpacePositionBenchmark.timer then
        showSpacePositionBenchmark.timer:stop()
        showSpacePositionBenchmark.timer = nil
    end
    if showSpacePositionBenchmark.views then
        for _, view in ipairs(showSpacePositionBenchmark.views) do
            view:delete()
        end
        showSpacePositionBenchmark.views = nil
    end
    if showSpacePositionBenchmark.helper then
        showSpacePositionBenchmark.helper:terminate()
        showSpacePositionBenchmark.helper = nil
    end
    if showSpacePositionBenchmark.croppedRings then
        for _, ring in ipairs(showSpacePositionBenchmark.croppedRings) do
            ring.canvas:delete()
        end
        showSpacePositionBenchmark.croppedRings = nil
    end
    if showSpacePositionBenchmark.row then
        live.deleteSampleRow(showSpacePositionBenchmark.row)
        showSpacePositionBenchmark.row = nil
    end
end

-- Show a ring in each of `states` (e.g. busy, ready) moving at `framesPerSecond`, drawn by `renderer`.
-- Redraw the canvas renderers on a timer, the way the live frame timer draws a row; hand any other to show_space_position_webview.lua, whose animation needs none.
function showSpacePositionBenchmark.start(
    framesPerSecond,
    states,
    renderer
)
    showSpacePositionBenchmark.stop()
    local startedAt = hs.timer.secondsSinceEpoch()
    local sessions = {}
    for position, state in ipairs(states) do
        -- Stagger when each ring took its state, so ready rings rank and fade apart as a live row's do.
        sessions[position] = { state = state, since = startedAt - position * 60 }
    end

    -- Focus the home triangle, so every ring draws as one on another Space.
    local row = live.newSampleRow(#states, 0)
    local screenFrame = hs.screen.mainScreen():frame()
    local size = live.sampleRowSize(row, SAMPLE_SETTINGS)
    local origin = {
        x = screenFrame.x + SCREEN_INSET,
        y = screenFrame.y + screenFrame.h - size.h - SCREEN_INSET,
    }
    live.placeSampleRow(row, sessions, SAMPLE_SETTINGS, origin)
    showSpacePositionBenchmark.row = row
    if renderer == 'canvas' then
        showSpacePositionBenchmark.timer = hs.timer.doEvery(1 / framesPerSecond, function()
            live.drawSampleRow(row, sessions, SAMPLE_SETTINGS, hs.timer.secondsSinceEpoch())
        end)
    elseif renderer == 'canvas_cropped' then
        local rings = webviewRow.newCroppedCanvases(row, sessions, SAMPLE_SETTINGS, framesPerSecond)
        showSpacePositionBenchmark.croppedRings = rings
        showSpacePositionBenchmark.timer = hs.timer.doEvery(1 / framesPerSecond, function()
            webviewRow.drawCroppedCanvases(row, sessions, SAMPLE_SETTINGS, rings, hs.timer.secondsSinceEpoch())
        end)
    elseif renderer == 'core_animation_stepped' then
        showSpacePositionBenchmark.helper = webviewRow.showCoreAnimation(row, sessions, SAMPLE_SETTINGS, true, framesPerSecond)
    elseif renderer == 'core_animation_smooth' then
        showSpacePositionBenchmark.helper = webviewRow.showCoreAnimation(row, sessions, SAMPLE_SETTINGS, false, framesPerSecond)
    else
        showSpacePositionBenchmark.views = webviewRow.show(row, sessions, SAMPLE_SETTINGS, renderer, framesPerSecond)
    end
end

return showSpacePositionBenchmark
