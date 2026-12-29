-- Show a sample row in an hs.webview whose animation the compositor runs, so show_space_position_benchmark.lua can weigh it against the canvas the live dots repaint every frame.
-- Never draw a ring here: snapshot the elements show_space_position.lua's own code draws, or convert them to SVG as they are, so every renderer looks like the live dots.
-- Build each moving ring's loop from frames sampled evenly through its loop seconds, so it comes back around without a seam.
-- Copy the live frames onto a small canvas per moving ring too, so cropping can be weighed apart from WebKit.
-- Hand the sampled frames to show_space_position_core_animation.swift too, so Core Animation's render server can be weighed against both.

local live = showSpacePosition
if live == nil then
    error('show_space_position.lua must load before show_space_position_webview.lua')
end

local webviewRow = {}

-- Find the Core Animation helper's source beside this file, and its build in the temporary directory, where a stale build never lands in the repo; show_space_position_benchmark.sh builds it.
local MODULE_DIR = debug.getinfo(1, 'S').source:match('^@(.*/)')
webviewRow.CORE_ANIMATION_SOURCE = MODULE_DIR .. 'show_space_position_core_animation.swift'
webviewRow.CORE_ANIMATION_BINARY = hs.fs.temporaryDirectory() .. 'show_space_position_core_animation'

-- Pad a ring's snapshot past its outermost stroke, so antialiasing at the edge never clips.
local CROP_PAD = 2
-- Name each renderer this module offers: how it draws a moving ring, whether its frames step at the sampled rate rather than ease at the display's own, and whether each moving ring gets its own webview cropped to it.
-- Draw a ring as `flipbook` (a strip of snapshots slid along), `rotate` (a snapshot of its arc spun by a CSS transform, the compositor's own job) or `svg` (its elements as SVG shapes).
webviewRow.RENDERERS = {
    flipbook = {
        draw = 'flipbook',
        stepped = true,
        cropped = false,
    },
    flipbook_cropped = {
        draw = 'flipbook',
        stepped = true,
        cropped = true,
    },
    rotate_smooth = {
        draw = 'rotate',
        stepped = false,
        cropped = false,
    },
    rotate_smooth_cropped = {
        draw = 'rotate',
        stepped = false,
        cropped = true,
    },
    rotate_stepped = {
        draw = 'rotate',
        stepped = true,
        cropped = false,
    },
    rotate_stepped_cropped = {
        draw = 'rotate',
        stepped = true,
        cropped = true,
    },
    svg_smooth = {
        draw = 'svg',
        stepped = false,
        cropped = false,
    },
    svg_smooth_cropped = {
        draw = 'svg',
        stepped = false,
        cropped = true,
    },
    svg_stepped = {
        draw = 'svg',
        stepped = true,
        cropped = false,
    },
    svg_stepped_cropped = {
        draw = 'svg',
        stepped = true,
        cropped = true,
    },
}

-- Return a canvas color table as { red, green, blue, alpha }, reading a white-only color as gray.
local function rgbaOf(color)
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

-- Name each Core Animation renderer: whether its loops hold per frame rather than ease at the display's own rate, whether it draws rings as bitmaps up front rather than as shapes the render server draws, and whether it asks the render server to tick no faster than the frames.
webviewRow.CORE_ANIMATION_RENDERERS = {
    core_animation_bitmap = {
        stepped = true,
        bitmap = true,
        capped = false,
    },
    core_animation_bitmap_capped = {
        stepped = true,
        bitmap = true,
        capped = true,
    },
    core_animation_capped = {
        stepped = true,
        bitmap = false,
        capped = true,
    },
    core_animation_smooth = {
        stepped = false,
        bitmap = false,
        capped = false,
    },
    core_animation_stepped = {
        stepped = true,
        bitmap = false,
        capped = false,
    },
}

-- Return the CSS rgba() for a canvas color table.
local function cssColor(color)
    local rgba = rgbaOf(color)
    return string.format(
        'rgba(%d, %d, %d, %.4f)',
        math.floor(rgba[1] * 255 + 0.5),
        math.floor(rgba[2] * 255 + 0.5),
        math.floor(rgba[3] * 255 + 0.5),
        rgba[4]
    )
end

-- Return the alpha of a canvas color table, or 1 when it names none.
local function alphaOf(color)
    if color == nil then
        return 1
    end
    return color.alpha or 1
end

-- Return each moving ring's position in `sessions` and its loop seconds, in row order, which is the order the motion canvas draws them in.
local function movingRings(sessions)
    local rings = {}
    for position, session in ipairs(sessions) do
        local loopSeconds = live.loopSecondsOf(session.state)
        if loopSeconds ~= nil then
            rings[#rings + 1] = {
                position = position,
                loopSeconds = loopSeconds,
            }
        end
    end
    return rings
end

-- Return `sessions` with every moving ring but the one at `keep` turned to a ring with no session, so the motion canvas draws that ring alone.
local function isolatedSessions(
    sessions,
    rings,
    keep
)
    local isolated = {}
    for position, session in ipairs(sessions) do
        isolated[position] = session
    end
    for _, ring in ipairs(rings) do
        if ring.position ~= keep then
            isolated[ring.position] = {
                state = 'none',
                since = sessions[ring.position].since,
            }
        end
    end
    return isolated
end

-- Return the motion canvas's elements once `row` draws `sessions` at `seconds`.
local function motionElementsAt(
    row,
    sessions,
    settings,
    seconds
)
    live.drawSampleRow(row, sessions, settings, seconds)
    return row.dotsMotion:canvasElements()
end

-- Mark each ring with the range of motion elements it draws: its own count, drawn alone, after every earlier ring's.
local function assignElementRanges(
    row,
    sessions,
    settings,
    rings,
    startedAt
)
    local offset = 0
    for _, ring in ipairs(rings) do
        local alone = isolatedSessions(sessions, rings, ring.position)
        local count = #motionElementsAt(row, alone, settings, startedAt)
        ring.first = offset + 1
        ring.last = offset + count
        offset = offset + count
    end
end

-- Sample each ring's own elements at evenly spaced moments through its loop, from the whole row drawn as it is, so badges and ranks match the live row.
local function sampleRingFrames(
    row,
    sessions,
    settings,
    rings,
    startedAt,
    framesPerSecond
)
    for _, ring in ipairs(rings) do
        local frameCount = math.max(1, math.floor(ring.loopSeconds * framesPerSecond + 0.5))
        ring.frames = {}
        for frame = 1, frameCount do
            local seconds = startedAt + (frame - 1) * ring.loopSeconds / frameCount
            local elements = motionElementsAt(row, sessions, settings, seconds)
            local own = {}
            for index = ring.first, ring.last do
                own[#own + 1] = elements[index]
            end
            ring.frames[frame] = own
        end
    end
end

-- Return the smallest rectangle holding every element in every frame, padded, so one crop fits the whole loop.
local function boundsOf(frames)
    local left = math.huge
    local top = math.huge
    local right = -math.huge
    local bottom = -math.huge
    for _, elements in ipairs(frames) do
        for _, element in ipairs(elements) do
            local box = nil
            if element.type == 'arc' then
                local reach = element.radius + (element.strokeWidth or 1)
                box = { x = element.center.x - reach, y = element.center.y - reach, w = 2 * reach, h = 2 * reach }
            elseif element.type == 'circle' then
                local reach = element.radius + (element.strokeWidth or 1)
                box = { x = element.center.x - reach, y = element.center.y - reach, w = 2 * reach, h = 2 * reach }
            else
                box = element.frame
            end
            left = math.min(left, box.x)
            top = math.min(top, box.y)
            right = math.max(right, box.x + box.w)
            bottom = math.max(bottom, box.y + box.h)
        end
    end
    left = math.floor(left - CROP_PAD)
    top = math.floor(top - CROP_PAD)
    return {
        x = left,
        y = top,
        w = math.ceil(right + CROP_PAD) - left,
        h = math.ceil(bottom + CROP_PAD) - top,
    }
end

-- Return a 2x PNG data URL of `elements` drawn by hs.canvas on a canvas the size of `size`, which keeps them exactly as the live dots draw them.
local function snapshotURL(
    elements,
    size
)
    local canvas = hs.canvas.new({ x = 0, y = 0, w = size.w, h = size.h })
    canvas:replaceElements(elements)
    local image = canvas:imageFromCanvas()
    canvas:delete()
    return image:encodeAsURLString(false, 'PNG')
end

-- Return `elements` moved by `dx`, `dy`, for drawing a cropped region at the canvas origin.
local function shiftedElements(
    elements,
    dx,
    dy
)
    local shifted = {}
    for index, element in ipairs(elements) do
        local copy = {}
        for key, value in pairs(element) do
            copy[key] = value
        end
        if copy.center ~= nil then
            copy.center = { x = copy.center.x + dx, y = copy.center.y + dy }
        end
        if copy.frame ~= nil then
            copy.frame = { x = copy.frame.x + dx, y = copy.frame.y + dy, w = copy.frame.w, h = copy.frame.h }
        end
        shifted[index] = copy
    end
    return shifted
end

-- Return the HTML for a ring's flipbook: its frames side by side in one snapshot, slid one frame along per step so the compositor never repaints them.
local function flipbookHTML(
    ring,
    framesPerSecond
)
    local bounds = boundsOf(ring.frames)
    local strip = {}
    for frame, elements in ipairs(ring.frames) do
        for _, element in ipairs(shiftedElements(elements, (frame - 1) * bounds.w - bounds.x, -bounds.y)) do
            strip[#strip + 1] = element
        end
    end
    local frameCount = #ring.frames
    local url = snapshotURL(strip, { w = bounds.w * frameCount, h = bounds.h })
    local name = 'flip' .. ring.position
    local lines = {
        string.format('<div style="position: absolute; left: %.2fpx; top: %.2fpx; width: %.2fpx; height: %.2fpx; overflow: hidden;">', bounds.x, bounds.y, bounds.w, bounds.h),
        string.format('<img src="%s" style="display: block; width: %.2fpx; height: %.2fpx; animation: %s %.4fs steps(%d) infinite;">', url, bounds.w * frameCount, bounds.h, name, ring.loopSeconds, frameCount),
        '</div>',
        string.format('<style>@keyframes %s { from { transform: translateX(0); } to { transform: translateX(-%.2fpx); } }</style>', name, bounds.w * frameCount),
    }
    return table.concat(lines, '\n')
end

-- Return whether `element` differs anywhere across `frames` at `index`, comparing the geometry and colors a moving ring changes.
local function elementMoves(
    frames,
    index
)
    local first = frames[1][index]
    if first.type ~= 'arc' and first.type ~= 'circle' then
        return false
    end
    for _, elements in ipairs(frames) do
        local element = elements[index]
        if element.type ~= first.type then
            error('a moving ring changed element type mid-loop, which svg can not animate')
        elseif element.radius ~= first.radius then
            return true
        elseif element.center.x ~= first.center.x then
            return true
        elseif element.center.y ~= first.center.y then
            return true
        elseif element.strokeWidth ~= first.strokeWidth then
            return true
        elseif alphaOf(element.strokeColor) ~= alphaOf(first.strokeColor) then
            return true
        elseif alphaOf(element.fillColor) ~= alphaOf(first.fillColor) then
            return true
        elseif element.startAngle ~= first.startAngle then
            return true
        elseif element.endAngle ~= first.endAngle then
            return true
        end
    end
    return false
end

-- Return the point at `degrees` on a circle, measured as hs.canvas measures arcs: clockwise from 12 o'clock.
local function pointAt(
    center,
    radius,
    degrees
)
    local radians = math.rad(degrees)
    return center.x + radius * math.sin(radians), center.y - radius * math.cos(radians)
end

-- Return the SVG paint attributes for a canvas element's fill and stroke.
local function paintAttributes(element)
    local action = element.action or 'strokeAndFill'
    local parts = {}
    if action == 'stroke' then
        parts[#parts + 1] = 'fill="none"'
    else
        parts[#parts + 1] = string.format('fill="%s"', cssColor(element.fillColor or { white = 1, alpha = 1 }))
    end
    if action == 'fill' then
        parts[#parts + 1] = 'stroke="none"'
    else
        parts[#parts + 1] = string.format('stroke="%s" stroke-width="%.3f"', cssColor(element.strokeColor or { white = 0, alpha = 1 }), element.strokeWidth or 1)
    end
    if element.strokeCapStyle == 'round' then
        parts[#parts + 1] = 'stroke-linecap="round"'
    end
    return table.concat(parts, ' ')
end

-- Return the CSS keyframe stops that turn the arc at `index` from its first frame's angle to each frame's, unwrapped so it keeps going round.
local function turnStops(
    frames,
    index
)
    local first = frames[1][index]
    local span = first.endAngle - first.startAngle
    local stops = {}
    local turned = 0
    local previous = first.startAngle
    for frame, elements in ipairs(frames) do
        local element = elements[index]
        if element.endAngle - element.startAngle ~= span then
            error('an arc changed its span mid-loop, which svg can only turn, not reshape')
        end
        local step = (element.startAngle - previous) % 360
        turned = turned + step
        previous = element.startAngle
        stops[#stops + 1] = string.format('%.4f%% { transform: rotate(%.4fdeg); }', (frame - 1) / #frames * 100, turned)
    end
    -- Close the loop on the turn the next loop's first frame starts from, so the arc keeps going round rather than spinning back.
    turned = turned + (first.startAngle - previous) % 360
    stops[#stops + 1] = string.format('100%% { transform: rotate(%.4fdeg); }', turned)
    return table.concat(stops, ' ')
end

-- Return the SVG for an arc as its first frame draws it, turned by CSS keyframes to each frame's start angle.
local function arcSVG(
    frames,
    index,
    name
)
    local first = frames[1][index]
    local span = first.endAngle - first.startAngle
    local startX, startY = pointAt(first.center, first.radius, first.startAngle)
    local endX, endY = pointAt(first.center, first.radius, first.endAngle)
    local largeArc = 0
    if span > 180 then
        largeArc = 1
    end
    local path = string.format('<path class="%s" d="M %.3f %.3f A %.3f %.3f 0 %d 1 %.3f %.3f" %s/>', name, startX, startY, first.radius, first.radius, largeArc, endX, endY, paintAttributes(first))
    local style = string.format('.%s { transform-origin: %.3fpx %.3fpx; } @keyframes %s { %s }', name, first.center.x, first.center.y, name, turnStops(frames, index))
    return path, style
end

-- Return the SVG for a circle as its first frame draws it, its radius, center, stroke and opacities set by CSS keyframes from each frame.
local function circleSVG(
    frames,
    index,
    name
)
    local first = frames[1][index]
    local stops = {}
    for frame, elements in ipairs(frames) do
        local element = elements[index]
        stops[#stops + 1] = string.format(
            '%.4f%% { r: %.3fpx; cx: %.3fpx; cy: %.3fpx; stroke-width: %.3fpx; stroke-opacity: %.4f; fill-opacity: %.4f; }',
            (frame - 1) / #frames * 100,
            element.radius,
            element.center.x,
            element.center.y,
            element.strokeWidth or 1,
            alphaOf(element.strokeColor),
            alphaOf(element.fillColor)
        )
    end
    stops[#stops + 1] = string.format(
        '100%% { r: %.3fpx; cx: %.3fpx; cy: %.3fpx; stroke-width: %.3fpx; stroke-opacity: %.4f; fill-opacity: %.4f; }',
        first.radius,
        first.center.x,
        first.center.y,
        first.strokeWidth or 1,
        alphaOf(first.strokeColor),
        alphaOf(first.fillColor)
    )
    local circle = string.format('<circle class="%s" cx="%.3f" cy="%.3f" r="%.3f" %s/>', name, first.center.x, first.center.y, first.radius, paintAttributes(first))
    local style = string.format('@keyframes %s { %s }', name, table.concat(stops, ' '))
    return circle, style
end

-- Return whether the element at `index` only turns across `frames`: an arc whose span, size, stroke and colors hold while its angle changes.
local function arcOnlyTurns(
    frames,
    index
)
    local first = frames[1][index]
    if first.type ~= 'arc' then
        return false
    end
    for _, elements in ipairs(frames) do
        local element = elements[index]
        if element.type ~= 'arc' then
            return false
        elseif element.endAngle - element.startAngle ~= first.endAngle - first.startAngle then
            return false
        elseif element.radius ~= first.radius then
            return false
        elseif element.center.x ~= first.center.x then
            return false
        elseif element.center.y ~= first.center.y then
            return false
        elseif element.strokeWidth ~= first.strokeWidth then
            return false
        elseif alphaOf(element.strokeColor) ~= alphaOf(first.strokeColor) then
            return false
        elseif alphaOf(element.fillColor) ~= alphaOf(first.fillColor) then
            return false
        end
    end
    return true
end

-- Return the index of the arc every moving element of `ring` turns with, or nil when some moving element does more than turn with it, so one spun snapshot can't draw the ring.
local function turningLeader(ring)
    local frames = ring.frames
    local leader = nil
    for index = 1, #frames[1] do
        if not elementMoves(frames, index) then
            -- Skip an element that holds still; the snapshot over the spun one draws it.
        elseif not arcOnlyTurns(frames, index) then
            return nil
        elseif leader == nil then
            leader = index
        else
            for _, elements in ipairs(frames) do
                local turned = (elements[index].startAngle - frames[1][index].startAngle) % 360
                local leaderTurned = (elements[leader].startAngle - frames[1][leader].startAngle) % 360
                if turned ~= leaderTurned then
                    return nil
                elseif elements[index].center.x ~= elements[leader].center.x then
                    return nil
                elseif elements[index].center.y ~= elements[leader].center.y then
                    return nil
                end
            end
        end
    end
    return leader
end

-- Return the HTML for a ring whose moving parts only turn: a snapshot of them spun by a CSS transform under a snapshot of its still parts, or its flipbook when the ring does more than turn.
local function rotateHTML(
    ring,
    stepped,
    framesPerSecond
)
    local leader = turningLeader(ring)
    if leader == nil then
        return flipbookHTML(ring, framesPerSecond), ''
    end
    local frames = ring.frames
    local moving = {}
    local still = {}
    for index, element in ipairs(frames[1]) do
        if elementMoves(frames, index) then
            if #still > 0 then
                error('a moving element sits over a still one, which the snapshot over the spun one would hide')
            end
            moving[#moving + 1] = element
        else
            still[#still + 1] = element
        end
    end
    local bounds = boundsOf(frames)
    local center = frames[1][leader].center
    local name = 'turn' .. ring.position
    local timing = 'linear'
    if stepped then
        timing = 'step-end'
    end
    local lines = {
        string.format(
            '<img class="%s" src="%s" style="position: absolute; left: %.2fpx; top: %.2fpx; width: %.2fpx; height: %.2fpx;">',
            name,
            snapshotURL(shiftedElements(moving, -bounds.x, -bounds.y), bounds),
            bounds.x,
            bounds.y,
            bounds.w,
            bounds.h
        ),
    }
    if #still > 0 then
        lines[#lines + 1] = string.format(
            '<img src="%s" style="position: absolute; left: %.2fpx; top: %.2fpx; width: %.2fpx; height: %.2fpx;">',
            snapshotURL(shiftedElements(still, -bounds.x, -bounds.y), bounds),
            bounds.x,
            bounds.y,
            bounds.w,
            bounds.h
        )
    end
    local style = string.format(
        '.%s { transform-origin: %.3fpx %.3fpx; will-change: transform; animation: %s %.4fs %s infinite; } @keyframes %s { %s }',
        name,
        center.x - bounds.x,
        center.y - bounds.y,
        name,
        ring.loopSeconds,
        timing,
        name,
        turnStops(frames, leader)
    )
    return table.concat(lines, '\n'), style
end

-- Return the SVG shapes and CSS for every ring's moving elements, and the elements that hold still, which a snapshot draws over them.
local function svgParts(
    rings,
    stepped
)
    local shapes = {}
    local styles = {}
    local still = {}
    local timing = 'linear'
    if stepped then
        timing = 'step-end'
    end
    for _, ring in ipairs(rings) do
        local seenStill = false
        for index = 1, #ring.frames[1] do
            local element = ring.frames[1][index]
            if not elementMoves(ring.frames, index) then
                still[#still + 1] = element
                seenStill = true
            elseif seenStill then
                error('a moving element sits over a still one, which the snapshot over the SVG would hide')
            else
                local name = string.format('ring%d_%d', ring.position, index)
                local shape = nil
                local style = nil
                if element.type == 'arc' then
                    shape, style = arcSVG(ring.frames, index, name)
                else
                    shape, style = circleSVG(ring.frames, index, name)
                end
                shapes[#shapes + 1] = shape
                styles[#styles + 1] = style
                styles[#styles + 1] = string.format('.%s { animation: %s %.4fs %s infinite; }', name, name, ring.loopSeconds, timing)
            end
        end
    end
    return shapes, styles, still
end

-- Return the HTML and CSS for `rings`' moving parts, drawn as `spec` says, in the row's own coordinates.
local function ringsHTML(
    rings,
    spec,
    size,
    framesPerSecond
)
    local body = {}
    local styles = {}
    if spec.draw == 'flipbook' then
        for _, ring in ipairs(rings) do
            body[#body + 1] = flipbookHTML(ring, framesPerSecond)
        end
    elseif spec.draw == 'rotate' then
        for _, ring in ipairs(rings) do
            local html, style = rotateHTML(ring, spec.stepped, framesPerSecond)
            body[#body + 1] = html
            styles[#styles + 1] = style
        end
    elseif spec.draw == 'svg' then
        local shapes, shapeStyles, still = svgParts(rings, spec.stepped)
        body[#body + 1] = string.format('<svg width="%.2f" height="%.2f" style="position: absolute; left: 0; top: 0;">%s</svg>', size.w, size.h, table.concat(shapes, '\n'))
        if #still > 0 then
            body[#body + 1] = string.format('<img src="%s" style="position: absolute; left: 0; top: 0; width: %.2fpx; height: %.2fpx;">', snapshotURL(still, size), size.w, size.h)
        end
        styles = shapeStyles
    else
        error('unknown webview drawing: ' .. tostring(spec.draw))
    end
    return table.concat(body, '\n'), table.concat(styles, '\n')
end

-- Return a transparent page holding `body`, styled by `styles`.
local function documentHTML(
    body,
    styles
)
    local lines = {
        '<!DOCTYPE html><html><head><style>',
        'html, body { margin: 0; background: transparent; overflow: hidden; }',
        styles,
        '</style></head><body>',
        body,
        '</body></html>',
    }
    return table.concat(lines, '\n')
end

-- Return the HTML for the whole row: the live still row's snapshot under the chosen renderer's moving rings.
local function rowHTML(
    row,
    rings,
    spec,
    framesPerSecond
)
    local size = row.dots:frame()
    local still = {
        string.format('<img src="%s" style="position: absolute; left: 0; top: 0; width: %.2fpx; height: %.2fpx;">', row.dots:imageFromCanvas():encodeAsURLString(false, 'PNG'), size.w, size.h),
        string.format('<img src="%s" style="position: absolute; left: 0; top: 0; width: %.2fpx; height: %.2fpx;">', row.dotsHover:imageFromCanvas():encodeAsURLString(false, 'PNG'), size.w, size.h),
    }
    local body, styles = ringsHTML(rings, spec, size, framesPerSecond)
    return documentHTML(table.concat(still, '\n') .. '\n' .. body, styles)
end

-- Return the HTML for one ring's own webview, its moving parts shifted so `bounds` lands at the page's origin.
local function croppedHTML(
    row,
    ring,
    spec,
    bounds,
    framesPerSecond
)
    local body, styles = ringsHTML({ ring }, spec, row.dots:frame(), framesPerSecond)
    local shifted = string.format('<div style="position: absolute; left: %.2fpx; top: %.2fpx;">%s</div>', -bounds.x, -bounds.y, body)
    return documentHTML(shifted, styles)
end

-- Return a shown, borderless, transparent webview at `frame` on `level`, showing `html`.
local function newView(
    frame,
    level,
    html
)
    local view = hs.webview.new(frame)
    view:windowStyle({ 'borderless' })
    view:transparent(true)
    view:shadow(false)
    view:level(level)
    view:allowTextEntry(false)
    view:html(html)
    view:show()
    return view
end

-- Show `sessions` on `row`, placed by the live sample row functions, in webviews drawn by `renderer` at `framesPerSecond`; return the views.
-- Give a cropped renderer one webview per moving ring over the row's still canvases, which never redraw; give any other one webview for the whole row.
function webviewRow.show(
    row,
    sessions,
    settings,
    renderer,
    framesPerSecond
)
    local spec = webviewRow.RENDERERS[renderer]
    if spec == nil then
        error('unknown webview renderer: ' .. tostring(renderer))
    end
    row.dots:hide()
    row.dotsMotion:hide()
    row.dotsHover:hide()
    local startedAt = hs.timer.secondsSinceEpoch()
    local rings = movingRings(sessions)
    assignElementRanges(row, sessions, settings, rings, startedAt)
    sampleRingFrames(row, sessions, settings, rings, startedAt, framesPerSecond)

    -- Draw the still row last as the whole row stands, so its canvases hold every ring's still parts.
    live.drawSampleRow(row, sessions, settings, startedAt)
    row.dotsMotion:hide()
    local rowFrame = row.dots:frame()
    local level = row.dots:level()
    local views = {}
    if spec.cropped then
        row.dots:show()
        row.dotsHover:show()
        for _, ring in ipairs(rings) do
            local bounds = boundsOf(ring.frames)
            local frame = {
                x = rowFrame.x + bounds.x,
                y = rowFrame.y + bounds.y,
                w = bounds.w,
                h = bounds.h,
            }
            views[#views + 1] = newView(frame, level, croppedHTML(row, ring, spec, bounds, framesPerSecond))
        end
    else
        row.dots:hide()
        row.dotsHover:hide()
        views[1] = newView(rowFrame, level, rowHTML(row, rings, spec, framesPerSecond))
    end
    return views
end

-- Give each moving ring of `row` a canvas of its own, cropped to the space it moves through over a loop, on the motion canvas's level; return the rings.
-- Hide the row's own motion canvas, which keeps drawing unseen as the source drawCroppedCanvases copies from.
function webviewRow.newCroppedCanvases(
    row,
    sessions,
    settings,
    framesPerSecond
)
    local startedAt = hs.timer.secondsSinceEpoch()
    local rings = movingRings(sessions)
    assignElementRanges(row, sessions, settings, rings, startedAt)
    sampleRingFrames(row, sessions, settings, rings, startedAt, framesPerSecond)
    live.drawSampleRow(row, sessions, settings, startedAt)
    row.dotsMotion:hide()
    local rowFrame = row.dots:frame()
    for _, ring in ipairs(rings) do
        ring.bounds = boundsOf(ring.frames)
        ring.canvas = hs.canvas.new({
            x = rowFrame.x + ring.bounds.x,
            y = rowFrame.y + ring.bounds.y,
            w = ring.bounds.w,
            h = ring.bounds.h,
        })
        ring.canvas:level(row.dotsMotion:level())
        ring.canvas:behavior(row.dotsMotion:behavior())
        ring.canvas:show()
    end
    return rings
end

-- Draw `row` at `seconds` on its hidden motion canvas, as the live frame timer does, then copy each ring's elements onto its own canvas.
function webviewRow.drawCroppedCanvases(
    row,
    sessions,
    settings,
    rings,
    seconds
)
    live.drawSampleRow(row, sessions, settings, seconds)
    local elements = row.dotsMotion:canvasElements()
    for _, ring in ipairs(rings) do
        local own = {}
        for index = ring.first, ring.last do
            own[#own + 1] = elements[index]
        end
        ring.canvas:replaceElements(shiftedElements(own, -ring.bounds.x, -ring.bounds.y))
    end
end

-- Return `element` as show_space_position_core_animation.swift reads a shape, painted as paintAttributes paints it.
local function helperShape(element)
    local shape = {
        type = element.type,
        x = element.center.x,
        y = element.center.y,
        radius = element.radius,
        strokeWidth = element.strokeWidth or 1,
        round = element.strokeCapStyle == 'round',
    }
    if element.type == 'arc' then
        shape.startAngle = element.startAngle
        shape.endAngle = element.endAngle
    end
    local action = element.action or 'strokeAndFill'
    if action ~= 'fill' then
        shape.stroke = rgbaOf(element.strokeColor or { white = 0, alpha = 1 })
    end
    if action ~= 'stroke' then
        shape.fill = rgbaOf(element.fillColor or { white = 1, alpha = 1 })
    end
    return shape
end

-- Return the Core Animation helper's binary, refusing one missing or older than its source; build it outside Hammerspoon, where swiftc can stall the whole app.
local function coreAnimationBinary()
    local built = hs.fs.attributes(webviewRow.CORE_ANIMATION_BINARY, 'modification')
    local edited = hs.fs.attributes(webviewRow.CORE_ANIMATION_SOURCE, 'modification')
    local build = string.format('swiftc -O -o "%s" "%s"', webviewRow.CORE_ANIMATION_BINARY, webviewRow.CORE_ANIMATION_SOURCE)
    if built == nil then
        error('build the Core Animation helper first: ' .. build)
    elseif built < edited then
        error('rebuild the Core Animation helper, which is older than its source: ' .. build)
    end
    return webviewRow.CORE_ANIMATION_BINARY
end

-- Show `sessions` on `row` with its moving rings drawn by the Core Animation helper as `renderer` names; return the helper's task.
-- Keep the row's still canvases showing, which never redraw, and hand the helper each moving ring's sampled frames plus a snapshot of their still parts.
function webviewRow.showCoreAnimation(
    row,
    sessions,
    settings,
    renderer,
    framesPerSecond
)
    local style = webviewRow.CORE_ANIMATION_RENDERERS[renderer]
    local binary = coreAnimationBinary()
    local startedAt = hs.timer.secondsSinceEpoch()
    local rings = movingRings(sessions)
    assignElementRanges(row, sessions, settings, rings, startedAt)
    sampleRingFrames(row, sessions, settings, rings, startedAt, framesPerSecond)
    live.drawSampleRow(row, sessions, settings, startedAt)
    row.dotsMotion:hide()
    local rowFrame = row.dots:frame()
    local spec = {
        stepped = style.stepped,
        bitmap = style.bitmap,
        capped = style.capped,
        framesPerSecond = framesPerSecond,
        frame = {
            x = rowFrame.x,
            y = rowFrame.y,
            w = rowFrame.w,
            h = rowFrame.h,
        },
        level = row.dotsMotion:level(),
        screenHeight = hs.screen.primaryScreen():fullFrame().h,
        rings = {},
    }
    local still = {}
    for _, ring in ipairs(rings) do
        local tracks = {}
        for index = 1, #ring.frames[1] do
            if not elementMoves(ring.frames, index) then
                still[#still + 1] = ring.frames[1][index]
            elseif #still > 0 then
                error('a moving element sits over a still one, which the snapshot over the helper would hide')
            else
                local track = {}
                for frame, elements in ipairs(ring.frames) do
                    track[frame] = helperShape(elements[index])
                end
                tracks[#tracks + 1] = track
            end
        end
        spec.rings[#spec.rings + 1] = {
            loopSeconds = ring.loopSeconds,
            tracks = tracks,
        }
    end
    if #still > 0 then
        local canvas = hs.canvas.new({ x = 0, y = 0, w = rowFrame.w, h = rowFrame.h })
        canvas:replaceElements(still)
        spec.still = hs.fs.temporaryDirectory() .. 'show_space_position_core_animation_still.png'
        canvas:imageFromCanvas():saveToFile(spec.still)
        canvas:delete()
    end
    local specPath = hs.fs.temporaryDirectory() .. 'show_space_position_core_animation.json'
    local file = io.open(specPath, 'w')
    file:write(hs.json.encode(spec))
    file:close()
    return hs.task.new(binary, nil, { specPath }):start()
end

return webviewRow
