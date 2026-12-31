-- Hold each task until it exits, since Hammerspoon can garbage-collect a running one nothing refers to.
local runningTasks = {}

function toggleBluetoothEnabled()
    return function()
        print('toggleBluetoothEnabled')
        local task = nil

        -- Run in the background so the headphone connect retries don't freeze Hammerspoon.
        task = hs.task.new(os.getenv('HOME') .. '/.dot-star/tools/hammerspoon/toggle_bluetooth.sh', function(exitCode, stdOut, stdErr)
            runningTasks[task] = nil
            print(stdOut, stdErr)
        end)
        runningTasks[task] = true
        task:start()
    end
end
hs.hotkey.bind({'option'}, 'b', toggleBluetoothEnabled())
