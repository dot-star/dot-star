-- Remember each window that gains focus, so a hop can focus a session window on another Space instead of driving Mission Control.
-- Hold the window objects: hs.window.get only finds windows on the Space in view, while a held object still focuses across Spaces.
-- Switch Spaces with `rememberedWindows.find(windowId):focus()`, never hs.spaces.gotoSpace: its Mission Control can stick zoomed out on the window picker.
-- Keep gotoSpace only as the fallback when no window on the target Space is reachable.

-- Poll often enough to catch a window you only pass through on the way somewhere else.
local POLL_SECONDS = 0.5

require('is_window_closed')

rememberedWindows = {}

local windowsById = {}

local function remember(window)
    if window == nil then
        return
    end
    windowsById[window:id()] = window
end

-- Return the window with `windowId` from those focus has seen, else from the Space in view; nil when neither reaches it.
function rememberedWindows.find(windowId)
    local window = windowsById[windowId]
    if window == nil then
        return hs.window.get(windowId)
    -- Forget a window that closed since it was remembered.
    elseif isWindowClosed(window) then
        windowsById[windowId] = nil
        return hs.window.get(windowId)
    end
    return window
end

-- Seed with the windows in view, so a reload doesn't start from nothing.
for _, window in ipairs(hs.window.allWindows()) do
    remember(window)
end

-- Keep the timer in a global so garbage collection can't stop it.
rememberedWindowsTimer = hs.timer.doEvery(POLL_SECONDS, function()
    remember(hs.window.focusedWindow())
end)
