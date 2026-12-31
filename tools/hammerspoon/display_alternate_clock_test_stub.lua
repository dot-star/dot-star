-- Stand in for Hammerspoon's `hs` with two screens, so display_alternate_clock_test.py can load the clock without a running Hammerspoon.
-- Offer each test's steps the globals below to move focus, change screens and report where every Space's clock sits.

local function newScreen(frame)
    local MENU_BAR_HEIGHT = 30
    local screen = {}
    function screen:fullFrame()
        return frame
    end
    function screen:frame()
        return {
            x = frame.x,
            y = frame.y + MENU_BAR_HEIGHT,
            w = frame.w,
            h = frame.h - MENU_BAR_HEIGHT,
        }
    end
    return screen
end

-- Hold the attached screens by id. Offset the laptop both ways, so a clock that ignores either origin lands off its corner.
screens = {
    external = newScreen({ x = 0, y = 0, w = 3000, h = 1400 }),
    laptop = newScreen({ x = 3000, y = 200, w = 1500, h = 900 }),
}

-- Map each Space to the screen it's on.
screenBySpace = {
    'external',
    'laptop',
    'laptop',
}

local TYPE_BY_SPACE = {
    'user',
    'user',
    'fullscreen',
}

local focusedSpace = 1
local onScreenChange
local onSpaceChange

-- Stand in for a timer, watcher, task or event tap, which never fires on its own here.
local function newIdleObject()
    local object = {}
    function object:start()
        return self
    end
    function object:stop()
    end
    function object:isRunning()
        return false
    end
    return object
end

local function newCanvas(frame)
    local canvas = {}
    function canvas:frame(newFrame)
        if newFrame ~= nil then
            frame = newFrame
        end
        return frame
    end
    function canvas:behavior()
    end
    function canvas:show()
    end
    function canvas:delete()
    end
    return canvas
end

hs = {
    canvas = {
        new = newCanvas,
    },
    eventtap = {
        event = {
            types = {},
        },
        new = newIdleObject,
    },
    screen = {
        find = function(id)
            return screens[id]
        end,
        mainScreen = function()
            return screens[screenBySpace[focusedSpace]]
        end,
        watcher = {
            new = function(callback)
                onScreenChange = callback
                return newIdleObject()
            end,
        },
    },
    spaces = {
        allSpaces = function()
            return { { 1, 2, 3 } }
        end,
        focusedSpace = function()
            return focusedSpace
        end,
        spaceDisplay = function(space)
            return screenBySpace[space]
        end,
        spaceType = function(space)
            return TYPE_BY_SPACE[space]
        end,
        watcher = {
            new = function(callback)
                onSpaceChange = callback
                return newIdleObject()
            end,
        },
    },
    task = {
        new = newIdleObject,
    },
    timer = {
        doAfter = newIdleObject,
        secondsSinceEpoch = function()
            return 0
        end,
    },
}

-- Switch to `space`, as a swipe or a click on its screen does.
function focusSpace(space)
    focusedSpace = space
    onSpaceChange()
end

-- Attach, resize or, with a nil `frame`, detach the screen `id`, then tell the clock the screens changed.
function changeScreen(id, frame)
    if frame == nil then
        screens[id] = nil
    else
        screens[id] = newScreen(frame)
    end
    onScreenChange()
end

-- Print each Space's clock as "<space> <left> <first row's top> <second row's top>".
function reportClocks()
    for space, pair in pairs(clocksBySpace) do
        local first = pair.a:frame()
        local second = pair.b:frame()
        print(string.format('%d %d %d %d', space, first.x, first.y, second.y))
    end
end
