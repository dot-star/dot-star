-- Go to the Space most in need of you on Option+N, in the order a closing session follows (`showSpacePosition.hopOrder`).
require('follow_closed_full_screen_space')
require('show_space_position')
require('wait_for_modifiers_up')
local screenSpaces = require('screen_spaces')

local function goToNextSpace()
    local focused = hs.spaces.focusedSpace()
    local screen = hs.screen.find(hs.spaces.spaceDisplay(focused)) or hs.screen.mainScreen()
    local spaces = screenSpaces.of(screen)
    local next = showSpacePosition.hopOrder(spaces, focused)[1]
    if next == nil then
        print('goToNextSpace: no other session or full-screen Space beside ' .. tostring(focused))
        return
    end
    print('goToNextSpace: Space ' .. focused .. ' -> ' .. next.space .. ' (' .. next.pickedBy .. ')')
    if nextSpaceModifierTimer then
        nextSpaceModifierTimer:stop()
    end

    -- Hold the timer globally: garbage collection drops an unreferenced timer before it fires.
    nextSpaceModifierTimer = waitForModifiersUp.run(function(timedOut)
        nextSpaceModifierTimer = nil
        followClosedFullScreenSpace.goTo(next.space, next.windowId)
    end)
end

hs.hotkey.bind({'option'}, 'n', goToNextSpace)
