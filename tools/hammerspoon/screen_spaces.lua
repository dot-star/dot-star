-- Share the lookup of a screen's Spaces, which `hs.spaces.spacesForScreen` raises on for a screen still attaching.
local screenSpaces = {}

-- Return the Spaces on `screen` in Mission Control order, or none for a missing screen or one still attaching, which has no UUID yet; a caller redraws or retries once screens settle.
function screenSpaces.of(screen)
    if screen == nil then
        return {}
    end
    local uuid = screen:getUUID()
    if uuid == nil then
        return {}
    end
    return hs.spaces.spacesForScreen(uuid) or {}
end

return screenSpaces
