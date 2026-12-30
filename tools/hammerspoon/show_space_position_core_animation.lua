-- Hand rows of looping rings to show_space_position_core_animation.swift, a helper process whose loops macOS's render server runs, so nothing repaints per frame.
-- Never draw a ring here: read the elements show_space_position.lua's own code draws, so the helper's rings look like the canvas's.
-- Leave a row on its canvas until the helper confirms showing it, and hand every row back through `onLost` when the helper dies, so a ring is never missing.
-- Keep one update in flight at a time and send only the latest state after it, since hs.task drops input written before the last write was read.

local coreAnimation = {}

local MODULE_DIR = debug.getinfo(1, 'S').source:match('^@(.*/)')
local SOURCE = MODULE_DIR .. 'show_space_position_core_animation.swift'
local BUILD_DIR = os.getenv('HOME') .. '/Library/Caches/dot-star'
-- Treat a helper this slow to confirm an update as hung.
local CONFIRM_SECONDS = 10
-- Leave the rows on their canvases once the helper has died this many times, rather than restart one that can't run.
local MAX_DEATHS = 3

-- Return where this version of the source gets built, named by its contents so a checkout never runs another's build.
function coreAnimation.binaryPath()
    local file = assert(io.open(SOURCE, 'r'))
    local source = file:read('a')
    file:close()
    return BUILD_DIR .. '/show_space_position_core_animation_' .. hs.hash.SHA256(source):sub(1, 12)
end

-- Return the shell command that builds the helper unless it's built already, failing quietly where no Swift compiler is installed.
-- Ask xcode-select first, since calling swiftc without a compiler pops up an install dialog.
function coreAnimation.buildCommand()
    local binary = coreAnimation.binaryPath()
    local steps = {
        string.format('test -x "%s"', binary),
        string.format('{ xcode-select --print-path && mkdir -p "%s" && swiftc -O -o "%s.new" "%s" && mv "%s.new" "%s"; }', BUILD_DIR, binary, SOURCE, binary, binary),
    }
    return table.concat(steps, ' || ')
end

-- Return a canvas color table as { red, green, blue, alpha }, reading a white-only color as gray.
function coreAnimation.rgbaOf(color)
    local red = color.red
    local green = color.green
    local blue = color.blue
    if red == nil then
        red = color.white or 0
        green = color.white or 0
        blue = color.white or 0
    end
    return {
        red,
        green,
        blue,
        color.alpha or 1,
    }
end

-- Return the alpha of a canvas color table, or 1 when it names none.
function coreAnimation.alphaOf(color)
    if color == nil then
        return 1
    end
    return color.alpha or 1
end

-- Return whether `element` differs anywhere across `frames` at `index`, comparing the geometry and colors a moving ring changes.
function coreAnimation.elementMoves(
    frames,
    index
)
    local first = frames[1][index]
    if first.type == 'arc' then
        -- Compare an arc below.
    elseif first.type == 'circle' then
        -- Compare a circle below.
    else
        return false
    end
    for _, elements in ipairs(frames) do
        local element = elements[index]
        if element.type ~= first.type then
            error('a moving ring changed element type mid-loop, which no renderer can animate')
        elseif element.radius ~= first.radius then
            return true
        elseif element.center.x ~= first.center.x then
            return true
        elseif element.center.y ~= first.center.y then
            return true
        elseif element.strokeWidth ~= first.strokeWidth then
            return true
        elseif element.startAngle ~= first.startAngle then
            return true
        elseif element.endAngle ~= first.endAngle then
            return true
        elseif coreAnimation.alphaOf(element.strokeColor) ~= coreAnimation.alphaOf(first.strokeColor) then
            return true
        elseif coreAnimation.alphaOf(element.fillColor) ~= coreAnimation.alphaOf(first.fillColor) then
            return true
        end
    end
    return false
end

-- Return a canvas color table as the helper reads a color: { white, alpha } for a gray, which hs.canvas paints in a color space of its own, or { red, green, blue, alpha }.
local function helperColor(color)
    if color.red == nil then
        return { color.white or 0, color.alpha or 1 }
    end
    return coreAnimation.rgbaOf(color)
end

-- Return `element` as the helper reads a shape, painted as hs.canvas paints it and shrunk by the matrix a minimized window's ring carries.
local function helperShape(element)
    local scale = 1
    local dx = 0
    local dy = 0
    if element.transformation ~= nil then
        scale = element.transformation.m11
        dx = element.transformation.tX
        dy = element.transformation.tY
    end
    local shape = {
        type = element.type,
        x = element.center.x * scale + dx,
        y = element.center.y * scale + dy,
        radius = element.radius * scale,
        strokeWidth = (element.strokeWidth or 1) * scale,
        round = element.strokeCapStyle == 'round',
    }
    if element.type == 'arc' then
        shape.startAngle = element.startAngle
        shape.endAngle = element.endAngle
    end
    local action = element.action or 'strokeAndFill'
    if action ~= 'fill' then
        shape.stroke = helperColor(element.strokeColor or { white = 0, alpha = 1 })
    end
    if action ~= 'stroke' then
        shape.fill = helperColor(element.fillColor or { white = 1, alpha = 1 })
    end
    return shape
end

-- Return a still element's looks as a string, reading the text out of a styled one, which JSON can't hold.
local function stillKey(element)
    local plain = {}
    for name, value in pairs(element) do
        if type(value) == 'userdata' then
            plain[name] = value:getString()
        else
            plain[name] = value
        end
    end
    return hs.inspect(plain)
end

-- Return a data URL of `elements` drawn by hs.canvas at `size`, which keeps them exactly as the row draws them.
local function pictureOf(
    elements,
    size
)
    local canvas = hs.canvas.new({ x = 0, y = 0, w = size.w, h = size.h })
    canvas:replaceElements(elements)
    local image = canvas:imageFromCanvas()
    canvas:delete()
    return image:encodeAsURLString(false, 'PNG')
end

-- Split a ring's `frames` into layers from the bottom up: a moving element's sampled shapes, or a run of still elements to picture together.
local function layersOf(frames)
    local layers = {}
    for index, first in ipairs(frames[1]) do
        if coreAnimation.elementMoves(frames, index) then
            local track = {}
            for frame, elements in ipairs(frames) do
                track[frame] = helperShape(elements[index])
            end
            layers[#layers + 1] = { track = track }
        elseif #layers == 0 then
            layers[#layers + 1] = { still = { first } }
        elseif layers[#layers].still == nil then
            layers[#layers + 1] = { still = { first } }
        else
            table.insert(layers[#layers].still, first)
        end
    end
    return layers
end

-- Return a string that changes whenever `row` would look or sit any different.
local function rowKey(row)
    local parts = {
        hs.json.encode({
            frame = row.frame,
            level = row.level,
            scale = row.scale,
            style = row.style,
        }),
    }
    for _, ring in ipairs(row.rings) do
        parts[#parts + 1] = tostring(ring.loopSeconds)
        for _, layer in ipairs(ring.layers) do
            if layer.track ~= nil then
                parts[#parts + 1] = hs.json.encode(layer.track)
            else
                for _, element in ipairs(layer.still) do
                    parts[#parts + 1] = stillKey(element)
                end
            end
        end
    end
    return table.concat(parts, '\n')
end

-- Return `row` as the helper reads it, its still parts drawn into pictures.
local function rowMessage(
    id,
    row
)
    local size = {
        w = row.frame.w / row.scale,
        h = row.frame.h / row.scale,
    }
    local rings = {}
    for position, ring in ipairs(row.rings) do
        local layers = {}
        for index, layer in ipairs(ring.layers) do
            if layer.track ~= nil then
                layers[index] = { track = layer.track }
            else
                layers[index] = { picture = pictureOf(layer.still, size) }
            end
        end
        rings[position] = {
            loopSeconds = ring.loopSeconds,
            layers = layers,
        }
    end
    return {
        id = id,
        onScreen = row.onScreen,
        frame = row.frame,
        level = row.level,
        scale = row.scale,
        style = row.style,
        rings = rings,
    }
end

-- Return a helper that builds and starts itself, calling `onShown(id)` when a row is first on screen and `onLost()` when every row went back to being unshown.
-- Take rows straight away; they wait for the helper to come up.
function coreAnimation.new(
    onShown,
    onLost
)
    local helper = {}
    local task = nil
    local builder = nil
    local watchdog = nil
    local stopped = false
    local deaths = 0
    local held = false
    local dirty = false
    local sequence = 0
    -- Map each row's id to what it should show, the key the helper last got and whether the helper has confirmed it.
    local rows = {}
    local removed = {}
    -- Remember what the update in flight carries, or nil while the helper is idle.
    local inFlight = nil

    local function stopWatchdog()
        if watchdog ~= nil then
            watchdog:stop()
            watchdog = nil
        end
    end

    local function send()
        if task == nil then
            return
        elseif inFlight ~= nil then
            return
        elseif not dirty then
            return
        end
        dirty = false
        sequence = sequence + 1
        inFlight = { sequence = sequence, ids = {} }
        local message = {
            sequence = sequence,
            held = held,
            rows = {},
            removed = removed,
        }
        removed = {}
        for id, entry in pairs(rows) do
            if entry.sentKey ~= entry.key then
                if entry.message == nil then
                    entry.message = rowMessage(id, entry.row)
                end
                entry.message.onScreen = entry.row.onScreen
                message.rows[#message.rows + 1] = entry.message
                entry.sentKey = entry.key
                inFlight.ids[#inFlight.ids + 1] = id
            end
        end
        task:setInput(hs.json.encode(message) .. '\n')
        watchdog = hs.timer.doAfter(CONFIRM_SECONDS, function()
            print('show_space_position_core_animation: no reply from the helper; stopping it')
            task:terminate()
        end)
    end

    local function confirm(output)
        if inFlight == nil then
            return
        elseif not ('\n' .. output):find('\n' .. inFlight.sequence .. '\n', 1, true) then
            return
        end
        stopWatchdog()
        local ids = inFlight.ids
        inFlight = nil
        for _, id in ipairs(ids) do
            local entry = rows[id]
            if entry == nil then
                -- Skip a row removed while its update was on the way.
            elseif not entry.shown then
                entry.shown = true
                onShown(id)
            end
        end
        send()
    end

    local start

    local function handleExit(
        exitCode,
        _,
        problem
    )
        stopWatchdog()
        task = nil
        inFlight = nil
        if stopped then
            return
        end
        deaths = deaths + 1
        print(string.format('show_space_position_core_animation: the helper quit with code %d: %s', exitCode, problem))
        for _, entry in pairs(rows) do
            entry.shown = false
            entry.sentKey = nil
        end
        dirty = true
        onLost()
        if deaths < MAX_DEATHS then
            start()
        end
    end

    start = function()
        task = hs.task.new(coreAnimation.binaryPath(), handleExit, function(_, output)
            confirm(output)
            return true
        end, {})
        task:start()
        send()
    end

    -- Show `row` as `id`: its `frame` and `level` on screen, its `scale` and `style`, whether its Space is `onScreen` and its `rings`, each a loop's seconds and its frames of canvas elements sampled evenly from the loop's start.
    function helper:draw(
        id,
        row
    )
        local rings = {}
        for position, ring in ipairs(row.rings) do
            rings[position] = {
                loopSeconds = ring.loopSeconds,
                layers = layersOf(ring.frames),
            }
        end
        local entry = rows[id]
        if entry == nil then
            entry = { shown = false }
            rows[id] = entry
        end
        entry.row = {
            onScreen = row.onScreen,
            frame = row.frame,
            level = row.level,
            scale = row.scale,
            style = row.style,
            rings = rings,
        }
        local key = rowKey(entry.row)
        if key ~= entry.key then
            entry.key = key
            entry.message = nil
        end
        if entry.key ~= entry.sentKey then
            dirty = true
        end
        send()
    end

    -- Send row `id` again even unchanged, so a window stranded on another Space gets replaced.
    function helper:refresh(id)
        if rows[id] ~= nil then
            rows[id].sentKey = nil
            dirty = true
            send()
        end
    end

    -- Take row `id` off screen; do nothing for one never drawn.
    function helper:remove(id)
        if rows[id] ~= nil then
            rows[id] = nil
            removed[#removed + 1] = id
            dirty = true
            send()
        end
    end

    -- Return whether the helper has confirmed showing row `id`.
    function helper:shows(id)
        if rows[id] == nil then
            return false
        end
        return rows[id].shown
    end

    -- Hold every row on its current frame while `hold`.
    function helper:hold(hold)
        if held ~= hold then
            held = hold
            dirty = true
            send()
        end
    end

    function helper:stop()
        stopped = true
        stopWatchdog()
        if builder ~= nil then
            builder:terminate()
        end
        if task ~= nil then
            task:terminate()
        end
    end

    builder = hs.task.new('/bin/sh', function(exitCode, _, problem)
        builder = nil
        if stopped then
            return
        elseif exitCode ~= 0 then
            print('show_space_position_core_animation: leaving the rings on their canvases; the helper did not build: ' .. problem)
            return
        end
        start()
    end, { '-c', coreAnimation.buildCommand() })
    builder:start()
    return helper
end

return coreAnimation
