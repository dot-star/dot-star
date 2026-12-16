-- Post the Claude window hook's notifications, one per terminal window, each raising its window when clicked.
-- Tag each notification with its window so a later post finds and replaces it, even after a config reload empties Lua state.
require('remember_focused_windows')

local claudeSessionNotifications = {}

local TAG_PREFIX = 'claude-session:'

-- Withdraw a notice nobody acted on: long enough to outlast a meeting or lunch away from the desk, short enough that a session abandoned today is gone by tomorrow.
local WITHDRAW_AFTER_SECONDS = 4 * 60 * 60

-- Focus the window, falling back to activating its app when the window is gone or sits in a background tab.
function claudeSessionNotifications.raise(windowId, bundleId)
    local window = rememberedWindows.find(windowId)
    if window ~= nil then
        window:focus()
        return 'raised window ' .. windowId
    end
    local app = hs.application.get(bundleId)
    if app == nil then
        return 'window ' .. windowId .. ' gone and app ' .. bundleId .. ' not running; nothing raised'
    end
    app:activate()
    return 'window ' .. windowId .. ' not visible (background tab?); activated ' .. bundleId .. ' instead'
end

-- Register the click handler a tag names; skip tags this module didn't make.
local function registerTag(tag)
    if tag:sub(1, #TAG_PREFIX) ~= TAG_PREFIX then
        return
    end
    local windowId, bundleId = tag:sub(#TAG_PREFIX + 1):match('^(%d+):(.*)$')
    if windowId == nil then
        return
    end
    -- Log each click, so a focus switch it caused shows up in the console beside the other window steps.
    hs.notify.register(tag, function()
        local outcome = claudeSessionNotifications.raise(tonumber(windowId), bundleId)
        print('claudeSessionNotifications: clicked notification for window ' .. windowId .. ': ' .. outcome)
    end)
end

local function tagFor(windowId, bundleId)
    return TAG_PREFIX .. windowId .. ':' .. bundleId
end

-- Remove the window's notification from Notification Center, if one is still showing.
function claudeSessionNotifications.withdraw(windowId, bundleId)
    local tag = tagFor(windowId, bundleId)
    for _, delivered in ipairs(hs.notify.deliveredNotifications()) do
        if delivered:getFunctionTag() == tag then
            delivered:withdraw()
        end
    end
    return 'notification withdrawn for window ' .. windowId
end

-- Replace the window's notification with a new one that stays in Notification Center until clicked, the next prompt or the backstop.
function claudeSessionNotifications.post(windowId, bundleId, title, message)
    local tag = tagFor(windowId, bundleId)
    claudeSessionNotifications.withdraw(windowId, bundleId)
    registerTag(tag)
    hs.notify.new(tag, {
        title = title,
        informativeText = message,
        -- Outlast hs.notify's 5-second default, which withdraws it before you look.
        withdrawAfter = WITHDRAW_AFTER_SECONDS,
    }):send()
    return 'notification dispatched for window ' .. windowId .. '; if invisible, allow Hammerspoon in System Settings > Notifications'
end

-- Register the handlers again for notifications posted before this load, since a reload drops every registered callback.
for _, delivered in ipairs(hs.notify.deliveredNotifications()) do
    local tag = delivered:getFunctionTag()
    if tag ~= nil then
        registerTag(tag)
    end
end

return claudeSessionNotifications
