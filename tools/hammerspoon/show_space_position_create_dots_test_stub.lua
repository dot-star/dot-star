-- Stand in for Hammerspoon's `hs` with one screen on a full-screen Space, so show_space_position_create_dots_test.py can load the dots without a running Hammerspoon.
-- Count everything the module creates, and offer each test's steps the globals below to fire timers and report the counts.

local SCREEN_FRAME = { x = 0, y = 0, w = 3000, h = 1400 }
local FOCUSED_SPACE = 2
local TYPE_BY_SPACE = {
    'user',
    'fullscreen',
    'fullscreen',
}

local created = {
    canvases = 0,
    eventtaps = 0,
    helpers = 0,
    pathwatchers = 0,
    repeating_timers = 0,
}
local reloads = 0
local pendingTimers = {}

-- Hold the saved settings, which a test fills in before loading the module.
savedSettings = {}

local screen = {}
function screen:fullFrame()
    return SCREEN_FRAME
end
function screen:frame()
    return SCREEN_FRAME
end
function screen:getUUID()
    return 'screen'
end
function screen:id()
    return 1
end
function screen:name()
    return 'screen'
end

-- Stand in for a timer, watcher or event tap, which never fires on its own here.
local function newIdleObject()
    local object = {}
    function object:start()
        return self
    end
    function object:stop()
    end
    return object
end

local function countIdleObject(kind)
    return function()
        created[kind] = created[kind] + 1
        return newIdleObject()
    end
end

local canvasMethods = {}
function canvasMethods:frame(newFrame)
    if newFrame ~= nil then
        self.place = newFrame
    end
    return self.place
end
function canvasMethods:level()
    return 0
end
function canvasMethods:isShowing()
    return self.showing == true
end
function canvasMethods:show()
    self.showing = true
end
function canvasMethods:hide()
    self.showing = false
end

-- Accept every drawing call the module makes without drawing anything.
for _, name in ipairs({
    'alpha',
    'behavior',
    'canvasMouseEvents',
    'clickActivating',
    'delete',
    'mouseCallback',
    'replaceElements',
    'transformation',
}) do
    canvasMethods[name] = function()
    end
end

local function newCanvas(frame)
    created.canvases = created.canvases + 1
    return setmetatable({ place = frame }, { __index = canvasMethods })
end

hs = {
    canvas = {
        matrix = {
            scale = function()
                return {}
            end,
        },
        new = newCanvas,
        windowLevels = {
            overlay = 0,
        },
    },
    caffeinate = {
        watcher = {
            new = newIdleObject,
        },
    },
    drawing = {
        getTextDrawingSize = function()
            return { w = 10, h = 10 }
        end,
    },
    eventtap = {
        event = {
            types = {},
        },
        new = countIdleObject('eventtaps'),
    },
    fs = {
        attributes = function()
            return nil
        end,
        dir = function()
            return function()
                return nil
            end
        end,
        mkdir = function()
        end,
    },
    host = {
        idleTime = function()
            return 0
        end,
    },
    mouse = {
        absolutePosition = function()
            return { x = -1, y = -1 }
        end,
    },
    pathwatcher = {
        new = countIdleObject('pathwatchers'),
    },
    reload = function()
        reloads = reloads + 1
    end,
    screen = {
        allScreens = function()
            return { screen }
        end,
        find = function()
            return screen
        end,
        mainScreen = function()
            return screen
        end,
        watcher = {
            new = newIdleObject,
        },
    },
    settings = {
        get = function(key)
            return savedSettings[key]
        end,
        set = function(key, value)
            savedSettings[key] = value
        end,
    },
    spaces = {
        activeSpaces = function()
            return { screen = FOCUSED_SPACE }
        end,
        allSpaces = function()
            return { screen = { 1, 2, 3 } }
        end,
        focusedSpace = function()
            return FOCUSED_SPACE
        end,
        spaceDisplay = function()
            return 'screen'
        end,
        spaceType = function(space)
            return TYPE_BY_SPACE[space]
        end,
        spacesForScreen = function()
            return { 1, 2, 3 }
        end,
        watcher = {
            new = newIdleObject,
        },
    },
    styledtext = {
        defaultFonts = {
            system = {
                name = 'system',
            },
        },
        fontInfo = function()
            return { ascender = 10, capHeight = 8 }
        end,
        new = function()
            return {}
        end,
    },
    timer = {
        doAfter = function(_, callback)
            pendingTimers[#pendingTimers + 1] = callback
            return newIdleObject()
        end,
        doEvery = countIdleObject('repeating_timers'),
        secondsSinceEpoch = function()
            return 0
        end,
    },
    window = {
        focusedWindow = function()
            return nil
        end,
    },
}

-- Stand in for the modules the dots load that reach past the calls above.
package.preload['claude_state_dir'] = function()
    return '/nonexistent'
end
package.preload['display_alternate_clock'] = function()
    function update_clock_position()
    end
    function alternateClockWidth()
        return 100
    end
    return true
end
package.preload['remember_focused_windows'] = function()
    return true
end
package.preload['show_space_position_core_animation'] = function()
    local helper = {}
    for _, name in ipairs({ 'draw', 'hold', 'refresh', 'remove' }) do
        helper[name] = function()
        end
    end
    return {
        new = function()
            created.helpers = created.helpers + 1
            return helper
        end,
    }
end

-- Run every one-shot timer set so far, as if its wait had passed.
function firePendingTimers()
    local callbacks = pendingTimers
    pendingTimers = {}
    for _, callback in ipairs(callbacks) do
        callback()
    end
end

-- Print each count as "<name> <count>".
function reportCounts()
    for name, count in pairs(created) do
        print(name .. ' ' .. count)
    end
    print('reloads ' .. reloads)
end
