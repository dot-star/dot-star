-- Reload Hammerspoon whenever a Lua file it loads changes, whether saved by hand or pulled in by `rbm`.
-- Compare a checksum of the files' contents against the one taken at load, so a touch that changes nothing (a rebase rewriting a file unchanged, an editor's swap file) never reloads.

-- Wait for a burst of writes to settle, so a rebase rewriting several files reloads once.
local SETTLE_SECONDS = 1

-- Find the folder this file sits in, the shipped modules' folder, without hardcoding where dot-star is installed.
local function moduleDirectory()
    local source = debug.getinfo(1, 'S').source
    return source:match('^@(.*)/[^/]*$')
end

-- Resolve symlinks, since the file system events arrive for the real path (`~/.dot-star` links into the checkout).
local watchedDirectories = {
    hs.fs.pathToAbsolute(hs.configdir),
    hs.fs.pathToAbsolute(moduleDirectory()),
}

-- List a folder's top-level Lua files in a stable order, the files `require` picks up from it.
local function listLuaFiles(directory)
    local files = {}
    for name in hs.fs.dir(directory) do
        if name:match('%.lua$') then
            table.insert(files, directory .. '/' .. name)
        end
    end
    table.sort(files)
    return files
end

-- Hash every watched Lua file's path and contents together, so an add, a delete or an edit all change it.
local function checksumLuaFiles()
    local parts = {}
    for _, directory in ipairs(watchedDirectories) do
        for _, path in ipairs(listLuaFiles(directory)) do
            local handle = io.open(path, 'r')
            if handle ~= nil then
                table.insert(parts, path)
                table.insert(parts, handle:read('a'))
                handle:close()
            end
        end
    end
    return hs.hash.SHA256(table.concat(parts, '\0'))
end

local loadedChecksum = checksumLuaFiles()

local function reloadIfChanged()
    if checksumLuaFiles() == loadedChecksum then
        return
    end
    print('reload_on_config_change: Lua files changed; reloading')
    hs.reload()
end

-- Keep the timer and watchers in globals so garbage collection can't stop them.
reloadOnConfigChangeTimer = hs.timer.delayed.new(SETTLE_SECONDS, reloadIfChanged)
reloadOnConfigChangeWatchers = {}
for _, directory in ipairs(watchedDirectories) do
    local watcher = hs.pathwatcher.new(directory, function()
        reloadOnConfigChangeTimer:start()
    end)
    watcher:start()
    table.insert(reloadOnConfigChangeWatchers, watcher)
end
