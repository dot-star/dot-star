-- Send Hammerspoon console output only to `hs` clients started with -C, the flag that asks for it.
-- hs.ipc registers every other client with console mode "none", a truthy string, so its print hook mirrors to them all.
-- A client stuck waiting on a reply then blocks each send, and the hook's reentrancy warning floods the console.
-- TODO: Replace with a Hammerspoon upgrade once a release carries https://github.com/Hammerspoon/hammerspoon/pull/3893, which skips "none" in hs.ipc itself.

local ipc = require('hs.ipc')

-- Store "none" as false: the print hook skips a falsy mode, and output from `hs -c` still stays out of the console.
-- Leave a client of any other shape untouched, so an upgrade that reshapes hs.ipc's internals can't break registering it.
local function dropUnaskedConsoleMode(instance)
    if type(instance) ~= 'table' then
        return
    elseif type(instance._cli) ~= 'table' then
        return
    elseif instance._cli.console == 'none' then
        instance._cli.console = false
    end
end

setmetatable(ipc.__registeredCLIInstances, {
    __newindex = function(instances, instanceID, instance)
        dropUnaskedConsoleMode(instance)
        rawset(instances, instanceID, instance)
    end,
})
