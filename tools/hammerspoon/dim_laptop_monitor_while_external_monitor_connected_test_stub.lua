-- Stand in for Hammerspoon's `hs` with a lit laptop screen, so dim_laptop_monitor_while_external_monitor_connected_test.py can load the dimmer without a running Hammerspoon.
-- Offer each test's steps the globals below to change screens, let the delay end and report the laptop screen's brightness.

local LAPTOP_NAME = 'Built-in Retina Display'

local laptopBrightness = 1.0
local attachedNames = { LAPTOP_NAME }
local onScreenChange
local pendingTimer
local settings = {}

local function newScreen(name)
    local screen = {}
    function screen:name()
        return name
    end
    function screen:getBrightness()
        -- Report no brightness for an external monitor, as Hammerspoon does when it can't read one.
        if name == LAPTOP_NAME then
            return laptopBrightness
        end
        return nil
    end
    function screen:setBrightness(brightness)
        assert(name == LAPTOP_NAME, 'only the laptop screen may change')
        laptopBrightness = brightness
    end
    return screen
end

hs = {
    configdir = arg[2],
    screen = {
        allScreens = function()
            local screens = {}
            for _, name in ipairs(attachedNames) do
                table.insert(screens, newScreen(name))
            end
            return screens
        end,
        find = function(pattern)
            for _, name in ipairs(attachedNames) do
                if name:match(pattern) then
                    return newScreen(name)
                end
            end
            return nil
        end,
        watcher = {
            new = function(callback)
                onScreenChange = callback
                return {
                    start = function(self)
                        return self
                    end,
                }
            end,
        },
    },
    settings = {
        clear = function(key)
            settings[key] = nil
        end,
        get = function(key)
            return settings[key]
        end,
        set = function(key, value)
            settings[key] = value
        end,
    },
    timer = {
        doAfter = function(_, callback)
            local timer = {}
            function timer:stop()
                if pendingTimer == self then
                    pendingTimer = nil
                end
            end
            timer.fire = callback
            pendingTimer = timer
            return timer
        end,
    },
}

-- Open the lid with these external monitors attached, then tell the dimmer the screens changed.
function attachMonitors(externalNames)
    attachedNames = { LAPTOP_NAME }
    for _, name in ipairs(externalNames) do
        table.insert(attachedNames, name)
    end
    onScreenChange()
end

-- Close the lid with these external monitors attached, which takes the laptop screen away.
function closeLid(externalNames)
    attachedNames = externalNames
    onScreenChange()
end

-- Let the delay before a dim run out.
function endDelay()
    if pendingTimer ~= nil then
        local timer = pendingTimer
        pendingTimer = nil
        timer.fire()
    end
end

function setLaptopBrightness(brightness)
    laptopBrightness = brightness
end

function reportBrightness()
    reportLine(laptopBrightness)
end
