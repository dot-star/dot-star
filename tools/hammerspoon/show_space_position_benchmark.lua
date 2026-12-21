-- Animate a row of busy sessions through show_space_position.lua's own drawing code, so a CPU measurement taken while it runs matches what a live row costs.
-- Never copy drawing code or dot constants into this file: a copy drifts from the live dots and measures something they don't do.
-- Reach a new need through show_space_position.lua's sample row functions instead, widening them there; show_space_position_test.py checks both.
-- Measure with show_space_position_benchmark.sh, which starts and stops it; or by hand:
--   hs -c "require('show_space_position_benchmark').start(12, 1)"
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

showSpacePositionBenchmark = showSpacePositionBenchmark or {}

function showSpacePositionBenchmark.stop()
    if showSpacePositionBenchmark.timer then
        showSpacePositionBenchmark.timer:stop()
        showSpacePositionBenchmark.timer = nil
    end
    if showSpacePositionBenchmark.row then
        live.deleteSampleRow(showSpacePositionBenchmark.row)
        showSpacePositionBenchmark.row = nil
    end
end

-- Show `busyCount` busy rings and redraw them `framesPerSecond` times a second, the way the live frame timer draws a row.
function showSpacePositionBenchmark.start(
    framesPerSecond,
    busyCount
)
    showSpacePositionBenchmark.stop()
    local startedAt = hs.timer.secondsSinceEpoch()
    local sessions = {}
    for position = 1, busyCount do
        sessions[position] = { state = 'busy', since = startedAt }
    end

    -- Focus the home triangle, so every busy ring draws as one on another Space.
    local row = live.newSampleRow(busyCount, 0)
    local screenFrame = hs.screen.mainScreen():frame()
    local size = live.sampleRowSize(row, SAMPLE_SETTINGS)
    local origin = {
        x = screenFrame.x + SCREEN_INSET,
        y = screenFrame.y + screenFrame.h - size.h - SCREEN_INSET,
    }
    live.placeSampleRow(row, sessions, SAMPLE_SETTINGS, origin)
    showSpacePositionBenchmark.row = row
    showSpacePositionBenchmark.timer = hs.timer.doEvery(1 / framesPerSecond, function()
        live.drawSampleRow(row, sessions, SAMPLE_SETTINGS, hs.timer.secondsSinceEpoch())
    end)
end

return showSpacePositionBenchmark
