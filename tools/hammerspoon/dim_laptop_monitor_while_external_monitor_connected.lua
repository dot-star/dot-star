-- Turn the laptop screen off while the saved external monitor is connected, then restore its brightness once the monitor is gone.
-- Save the first external monitor ever found, most likely the desk one, so a later one (a projector, a television) leaves the laptop screen on.
-- Edit ~/.hammerspoon/dim_laptop_monitor_while_external_monitor_connected_config.lua to pick another, or leave the name out to react to every monitor:
--   return {
--       external_monitor_name = "Example Monitor",
--   }

local CONFIG_MODULE = 'dim_laptop_monitor_while_external_monitor_connected_config'

-- Match the built-in screen by Lua pattern. macOS renamed it from "Color LCD" to "Built-in Retina Display", so an exact name breaks on the next rename.
local LAPTOP_MONITOR_NAME_PATTERN = '^Built%-in'
local EXTERNAL_MONITOR_OFF_TIMEOUT_SEC = 8

-- Save the brightness in hs.settings rather than a variable, so a Hammerspoon reload while dimmed can still restore it.
local LAPTOP_MONITOR_BRIGHTNESS_SETTINGS_KEY = 'laptop_monitor_brightness_before_dim'

-- Restore to at least a comfortable brightness, counted in taps of the brightness-down key below full.
local BRIGHTNESS_KEY_TAPS_TO_DARK = 16
local LAPTOP_MONITOR_MIN_RESTORED_BRIGHTNESS = 1 - 2 / BRIGHTNESS_KEY_TAPS_TO_DARK

-- Hold the watcher and the timer in the table this module returns, which require() keeps, so garbage collection can't stop them.
local laptopMonitorDimmer = {}

-- Check that the config exists rather than catching require's error, so a broken config still reports and never gets overwritten.
local function hasConfig()
    return package.searchpath(CONFIG_MODULE, package.path) ~= nil
end

-- Write the config naming the monitor to react to from now on.
local function saveExternalMonitor(screenName)
    if screenName == '' then
        print('new external monitor detected but not saved: it has no name')
        return
    end

    local configPath = hs.configdir .. '/' .. CONFIG_MODULE .. '.lua'
    local file, openError = io.open(configPath, 'w')
    if file == nil then
        print(string.format('new external monitor detected but not saved: "%s" (%s)', screenName, openError))
        return
    end
    file:write('return {\n')
    file:write(string.format('    external_monitor_name = %q,\n', screenName))
    file:write('}\n')
    file:close()
    print(string.format('new external monitor detected and saved: "%s"', screenName))
end

local function isLaptopMonitor(screenName)
    return screenName:match(LAPTOP_MONITOR_NAME_PATTERN) ~= nil
end

-- Return whether this external monitor turns the laptop screen off, saving it when it's the first one found.
local function isDimmingMonitor(screenName)
    if not hasConfig() then
        saveExternalMonitor(screenName)
        return true
    end

    local savedName = require(CONFIG_MODULE).external_monitor_name
    if savedName == nil then
        return true
    elseif savedName == screenName then
        return true
    end
    print(string.format('unsaved external monitor detected: "%s" (saved: "%s")', screenName, savedName))
    return false
end

local function turnOffLaptopMonitor()
    local laptopScreen = hs.screen.find(LAPTOP_MONITOR_NAME_PATTERN)

    -- Skip the dim when the built-in screen is gone (lid closed) by the time the delay ends.
    if laptopScreen == nil then
        print('no laptop screen to turn off')
        return
    end

    -- Keep the brightness saved by the first dim, since saving a dark screen's would restore it to dark.
    local brightness = laptopScreen:getBrightness()
    if brightness == 0.0 then
        print('laptop screen already off')
        return
    end
    hs.settings.set(LAPTOP_MONITOR_BRIGHTNESS_SETTINGS_KEY, brightness)
    laptopScreen:setBrightness(0)
    print('laptop screen turned off')
end

local function restoreLaptopMonitor()
    local brightness = hs.settings.get(LAPTOP_MONITOR_BRIGHTNESS_SETTINGS_KEY)
    if brightness == nil then
        print('no saved laptop screen brightness to restore')
        return
    end

    -- Keep the saved brightness while the built-in screen is gone (lid closed), so the next screen change restores it.
    local laptopScreen = hs.screen.find(LAPTOP_MONITOR_NAME_PATTERN)
    if laptopScreen == nil then
        print('no laptop screen to restore')
        return
    end
    brightness = math.max(brightness, LAPTOP_MONITOR_MIN_RESTORED_BRIGHTNESS)
    laptopScreen:setBrightness(brightness)
    hs.settings.clear(LAPTOP_MONITOR_BRIGHTNESS_SETTINGS_KEY)
    print(string.format('laptop screen restored to %s', brightness))
end

-- Stop a dim still waiting on its delay.
local function cancelPendingDim()
    if laptopMonitorDimmer.offTimer ~= nil then
        laptopMonitorDimmer.offTimer:stop()
        laptopMonitorDimmer.offTimer = nil
    end
end

function laptopMonitorDimmer.update()
    local laptopScreenOn = false
    local dimmingMonitorFound = false
    for _, screen in ipairs(hs.screen.allScreens()) do
        -- Treat a screen macOS gives no name as a blank one, so it can't stop the check with an error.
        local screenName = screen:name() or ''
        if isLaptopMonitor(screenName) then
            laptopScreenOn = screen:getBrightness() ~= 0.0
        elseif isDimmingMonitor(screenName) then
            dimmingMonitorFound = true
        end
    end
    print(string.format('laptop screen on: %s, dimming monitor found: %s', laptopScreenOn, dimmingMonitorFound))

    if not dimmingMonitorFound then
        -- Cancel first, so an unplug inside the delay doesn't black out the only screen left.
        cancelPendingDim()
        restoreLaptopMonitor()
    elseif laptopScreenOn then
        -- Restart the delay on each change, since plugging in a monitor or opening the lid sends several.
        cancelPendingDim()
        laptopMonitorDimmer.offTimer = hs.timer.doAfter(EXTERNAL_MONITOR_OFF_TIMEOUT_SEC, turnOffLaptopMonitor)
    end
end

laptopMonitorDimmer.screenWatcher = hs.screen.watcher.new(laptopMonitorDimmer.update):start()

-- Check once at load too, since the monitor may already be attached when Hammerspoon starts.
laptopMonitorDimmer.update()

return laptopMonitorDimmer
