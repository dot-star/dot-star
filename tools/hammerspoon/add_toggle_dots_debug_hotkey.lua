-- Toggle the dots' debug colors (the page_dots_pill tint and outline boxes) on Ctrl+Option+Cmd+D.
require('show_space_position')

local function toggleDotsDebug()
    local enabled = not showSpacePosition.isEnabled('page_dots_pill')
    showSpacePosition.set('page_dots_pill', enabled)
    if enabled then
        hs.alert.show('Dots debug on')
    else
        hs.alert.show('Dots debug off')
    end
end

hs.hotkey.bind({'ctrl', 'option', 'cmd'}, 'd', toggleDotsDebug)
