-- Stand in for Hammerspoon's `hs` with one window on one screen, so add_window_movement_hotkeys_test.py can load the layouts without a running Hammerspoon.

-- Start the screen away from the global origin, as a second display does.
local SCREEN_LEFT = 3000
local SCREEN_TOP = 200

-- Inset the usable area by a side Dock and the menu bar, so a layout that ignores either lands outside it.
local USABLE_AREA = {
    x = SCREEN_LEFT + 80,
    y = SCREEN_TOP + 30,
    w = 1200,
    h = 900,
}

-- Start the window at a place no layout uses, so a first press picks a layout's first position.
local windowFrame = {
    x = SCREEN_LEFT + 333,
    y = SCREEN_TOP + 222,
    w = 111,
    h = 111,
}

local function copyFrame(frame, left, top)
    return {
        x = frame.x + left,
        y = frame.y + top,
        w = frame.w,
        h = frame.h,
    }
end

local screen = {}
function screen:frame()
    return copyFrame(USABLE_AREA, 0, 0)
end
function screen:absoluteToLocal(frame)
    return copyFrame(frame, -SCREEN_LEFT, -SCREEN_TOP)
end
function screen:localToAbsolute(frame)
    return copyFrame(frame, SCREEN_LEFT, SCREEN_TOP)
end

local application = {}
function application:name()
    return 'Example'
end

local window = {}
function window:application()
    return application
end
function window:frame()
    return copyFrame(windowFrame, 0, 0)
end
function window:screen()
    return screen
end
function window:setFrame(frame)
    windowFrame = frame
end

hs = {
    hotkey = {
        bind = function()
        end,
    },
    timer = {
        new = function()
            return {}
        end,
    },
    window = {
        focusedWindow = function()
            return window
        end,
    },
}

-- Print the window's place inside the usable area as "<left> <top> <width> <height>".
function reportWindow()
    print(string.format(
        '%.0f %.0f %.0f %.0f',
        windowFrame.x - USABLE_AREA.x,
        windowFrame.y - USABLE_AREA.y,
        windowFrame.w,
        windowFrame.h
    ))
end
