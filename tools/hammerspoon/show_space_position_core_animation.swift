// Draw rows of moving rings with Core Animation, so the render server runs their loops and neither this process nor Hammerspoon does anything per frame.
// Read updates from standard input, one JSON object per line, as show_space_position_core_animation.lua writes them; print each one's sequence number once its rows are on screen.
// Quit when standard input closes, so the helper never outlives the Hammerspoon that started it.
// Turn an arc that only turns with a rotation; animate anything else through its sampled shapes and colors.
// Flip every ring through bitmaps of its frames instead when the row asks, to weigh the render server's shape drawing apart from its compositing.

import AppKit
import QuartzCore

struct Update: Decodable {
    let sequence: Int
    let held: Bool
    let rows: [RowUpdate]
    let removed: [Int]
}

struct RowUpdate: Decodable {
    let id: Int
    let onScreen: Bool
    let frame: Rect
    let level: Int
    let scale: Double
    let style: Style
    let rings: [Ring]
}

struct Style: Decodable {
    let stepped: Bool
    let bitmap: Bool
    let capped: Bool
    let framesPerSecond: Double
}

struct Rect: Decodable, Equatable {
    let x: Double
    let y: Double
    let w: Double
    let h: Double
}

struct Ring: Decodable {
    let loopSeconds: Double
    let layers: [Layer]
}

// Hold either a moving shape's sampled frames or a still picture the size of the row.
struct Layer: Decodable {
    let track: [Shape]?
    let picture: String?
}

struct Shape: Decodable, Equatable {
    let type: String
    let x: Double
    let y: Double
    let radius: Double
    let strokeWidth: Double
    let startAngle: Double?
    let endAngle: Double?
    let stroke: [Double]?
    let fill: [Double]?
    let round: Bool
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)

// Return the color for [white, alpha] or [red, green, blue, alpha], or nil for a paint the shape leaves off.
// Read both in the calibrated color spaces hs.canvas paints in, so a ring keeps its color when it changes hands.
func color(_ components: [Double]?) -> CGColor? {
    guard let components = components else {
        return nil
    }
    if components.count == 2 {
        return NSColor(calibratedWhite: components[0], alpha: components[1]).cgColor
    }
    return NSColor(calibratedRed: components[0], green: components[1], blue: components[2], alpha: components[3]).cgColor
}

// Return `shape`'s outline around `center`, reading arc angles as hs.canvas does: clockwise from 12 o'clock.
func outline(
    _ shape: Shape,
    center: CGPoint
) -> CGPath {
    let path = CGMutablePath()
    let radius = CGFloat(shape.radius)
    if shape.type == "circle" {
        path.addEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius))
    } else {
        // Turn hs.canvas's clockwise-from-12-o'clock degrees into Core Graphics' counterclockwise-from-3-o'clock radians.
        let start = CGFloat((90 - shape.startAngle!) * .pi / 180)
        let end = CGFloat((90 - shape.endAngle!) * .pi / 180)
        path.addArc(center: center, radius: radius, startAngle: start, endAngle: end, clockwise: true)
    }
    return path
}

// Forgive the rounding in an arc's sampled angles, in degrees, far below anything visible.
let SPAN_TOLERANCE = 0.001

// Return whether every shape in `track` is the first one turned: an arc whose angles alone change, its span held.
func onlyTurns(_ track: [Shape]) -> Bool {
    let first = track[0]
    if first.type != "arc" {
        return false
    }
    for shape in track {
        if shape.type != "arc" {
            return false
        } else if shape.x != first.x {
            return false
        } else if shape.y != first.y {
            return false
        } else if shape.radius != first.radius {
            return false
        } else if shape.strokeWidth != first.strokeWidth {
            return false
        } else if shape.stroke != first.stroke {
            return false
        } else if shape.fill != first.fill {
            return false
        } else if abs((shape.endAngle! - shape.startAngle!) - (first.endAngle! - first.startAngle!)) > SPAN_TOLERANCE {
            return false
        }
    }
    return true
}

// Hold one moment as Core Animation's clock and the wall clock each read it.
struct Moment {
    let media: Double
    let epoch: Double

    // Return the current moment, read off both clocks back to back.
    static func now() -> Moment {
        return Moment(
            media: CACurrentMediaTime(),
            epoch: Date().timeIntervalSince1970
        )
    }

    // Return the start time for a loop of `frameCount` frames at `framesPerSecond`, aligned to one shared tick grid so repeating durations like 17/12 never drift from whole ones like 2.0.
    func beginTime(
        frameCount: Int,
        framesPerSecond: Double
    ) -> Double {
        let tickNumber = (epoch * framesPerSecond).rounded(.down)
        let tickOffset = epoch - tickNumber / framesPerSecond
        let frameIndex = tickNumber.truncatingRemainder(dividingBy: Double(frameCount))
        return media - tickOffset - frameIndex / framesPerSecond
    }
}

// Paint one row's rings in its own size, pixel density and style, every loop timed from one moment.
struct Painter {
    let size: CGSize
    let scale: CGFloat
    let style: Style
    let moment: Moment

    // Return hs.canvas's point (`x`, `y`), measured down from the row's top, in the layers' space, measured up from its bottom.
    func point(
        x: Double,
        y: Double
    ) -> CGPoint {
        return CGPoint(x: x, y: size.height - y)
    }

    // Return whether two animation values match, so discrete loops can drop unchanged frames.
    func sameKeyframe(
        _ first: Any,
        _ second: Any
    ) -> Bool {
        if let a = first as? Double, let b = second as? Double {
            return a == b
        } else if CFGetTypeID(first as CFTypeRef) == CGColor.typeID, CFGetTypeID(second as CFTypeRef) == CGColor.typeID {
            return (first as! CGColor) == (second as! CGColor)
        } else if CFGetTypeID(first as CFTypeRef) == CGPath.typeID, CFGetTypeID(second as CFTypeRef) == CGPath.typeID {
            return (first as! CGPath) == (second as! CGPath)
        }
        return false
    }

    // Return an animation looping `keyPath` through `values` over `seconds`, held per value when stepped or eased toward `closing`, the next loop's first value, when smooth; nil when a stepped loop stays on one value.
    func loop(
        keyPath: String,
        values: [Any],
        closing: Any,
        seconds: Double
    ) -> CAKeyframeAnimation? {
        let animation = CAKeyframeAnimation(keyPath: keyPath)
        let frameCount = values.count
        var keyTimes: [NSNumber] = []
        if style.stepped {
            // Drop unchanged consecutive frames so resting periods never wake WindowServer, keeping the original frame count for timing.
            var kept: [Any] = [values[0]]
            keyTimes.append(NSNumber(value: 0.0))
            for index in 1..<frameCount {
                if !sameKeyframe(kept.last!, values[index]) {
                    kept.append(values[index])
                    keyTimes.append(NSNumber(value: Double(index) / Double(frameCount)))
                }
            }
            if kept.count == 1 {
                return nil
            }
            keyTimes.append(NSNumber(value: 1.0))
            animation.values = kept
            animation.calculationMode = .discrete
        } else {
            for index in 0...frameCount {
                keyTimes.append(NSNumber(value: Double(index) / Double(frameCount)))
            }
            animation.values = values + [closing]
            animation.calculationMode = .linear
        }
        animation.keyTimes = keyTimes
        animation.duration = seconds
        animation.repeatCount = .infinity
        // Keep the loop through a locked screen or a sleep, which can otherwise drop it for good.
        animation.isRemovedOnCompletion = false

        // Start in step with the clock hs.canvas draws by, so a ring changing hands between the two never jumps.
        // Share one reading of it and one tick grid across every loop, since separate readings or repeating durations scatter ticks that should land together.
        animation.beginTime = moment.beginTime(frameCount: frameCount, framesPerSecond: style.framesPerSecond)
        if style.capped {
            let rate = Float(style.framesPerSecond)
            animation.preferredFrameRateRange = CAFrameRateRange(minimum: rate, maximum: rate, preferred: rate)
        }
        return animation
    }

    // Return how far clockwise `to` sits past `from`, in degrees from 0 up to 360, so an arc keeps going round rather than spinning back.
    func forwardDegrees(
        from: Double,
        to: Double
    ) -> Double {
        let difference = (to - from).truncatingRemainder(dividingBy: 360)
        if difference < 0 {
            return difference + 360
        }
        return difference
    }

    // Return a shape layer painted as `shape` paints.
    func shapeLayer(_ shape: Shape) -> CAShapeLayer {
        let layer = CAShapeLayer()
        layer.contentsScale = scale
        layer.lineWidth = CGFloat(shape.strokeWidth)
        layer.strokeColor = color(shape.stroke)
        layer.fillColor = color(shape.fill)
        if shape.round {
            layer.lineCap = .round
        }
        return layer
    }

    // Attach `loop(...)` to `layer` when it actually animates.
    func addLoop(
        to layer: CALayer,
        keyPath: String,
        values: [Any],
        closing: Any,
        seconds: Double,
        key: String
    ) {
        if let animation = loop(keyPath: keyPath, values: values, closing: closing, seconds: seconds) {
            layer.add(animation, forKey: key)
        }
    }

    // Return the layer for an arc that only turns: its first frame drawn once, spun through each frame's turn.
    func turningLayer(
        _ track: [Shape],
        seconds: Double
    ) -> CALayer {
        let first = track[0]
        let reach = CGFloat(first.radius + first.strokeWidth)
        let layer = shapeLayer(first)
        layer.bounds = CGRect(x: 0, y: 0, width: 2 * reach, height: 2 * reach)
        layer.position = point(x: first.x, y: first.y)
        layer.path = outline(first, center: CGPoint(x: reach, y: reach))
        var turns: [Any] = []
        var turned = 0.0
        var previous = first.startAngle!
        for shape in track {
            turned += forwardDegrees(from: previous, to: shape.startAngle!)
            previous = shape.startAngle!
            // Turn clockwise, which Core Animation counts as negative.
            turns.append(-turned * .pi / 180)
        }
        turned += forwardDegrees(from: previous, to: first.startAngle!)
        addLoop(to: layer, keyPath: "transform.rotation.z", values: turns, closing: -turned * .pi / 180, seconds: seconds, key: "turn")
        return layer
    }

    // Return the layer for any other moving shape, animated through each frame's outline, stroke width and colors.
    func morphingLayer(
        _ track: [Shape],
        seconds: Double
    ) -> CALayer {
        let first = track[0]
        let layer = shapeLayer(first)
        layer.frame = CGRect(origin: .zero, size: size)
        layer.path = outline(first, center: point(x: first.x, y: first.y))
        var paths: [Any] = []
        var widths: [Any] = []
        var strokes: [Any] = []
        var fills: [Any] = []
        for shape in track {
            paths.append(outline(shape, center: point(x: shape.x, y: shape.y)))
            widths.append(shape.strokeWidth)
            strokes.append(color(shape.stroke) ?? CGColor.clear)
            fills.append(color(shape.fill) ?? CGColor.clear)
        }
        addLoop(to: layer, keyPath: "path", values: paths, closing: paths[0], seconds: seconds, key: "path")
        addLoop(to: layer, keyPath: "lineWidth", values: widths, closing: widths[0], seconds: seconds, key: "lineWidth")
        addLoop(to: layer, keyPath: "strokeColor", values: strokes, closing: strokes[0], seconds: seconds, key: "strokeColor")
        addLoop(to: layer, keyPath: "fillColor", values: fills, closing: fills[0], seconds: seconds, key: "fillColor")
        return layer
    }

    // Return `shape` drawn once into a bitmap `side` points square, centered on `center`.
    func bitmap(
        _ shape: Shape,
        side: CGFloat,
        center: CGPoint
    ) -> CGImage {
        let pixels = Int((side * scale).rounded(.up))
        let context = CGContext(
            data: nil,
            width: pixels,
            height: pixels,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        )!
        context.scaleBy(x: CGFloat(pixels) / side, y: CGFloat(pixels) / side)
        let layer = shapeLayer(shape)
        layer.path = outline(shape, center: center)
        layer.render(in: context)
        return context.makeImage()!
    }

    // Return the layer for any moving shape, flipped through a bitmap of each frame, so the render server never draws an outline.
    func bitmapLayer(
        _ track: [Shape],
        seconds: Double
    ) -> CALayer {
        let first = track[0]
        let middle = point(x: first.x, y: first.y)
        var reach = CGFloat(0)
        for shape in track {
            let drift = point(x: shape.x, y: shape.y)
            let offset = max(abs(drift.x - middle.x), abs(drift.y - middle.y))
            reach = max(reach, offset + CGFloat(shape.radius + shape.strokeWidth))
        }
        reach = reach.rounded(.up)
        var images: [Any] = []
        for shape in track {
            let drift = point(x: shape.x, y: shape.y)
            let center = CGPoint(x: reach + drift.x - middle.x, y: reach + drift.y - middle.y)
            images.append(bitmap(shape, side: 2 * reach, center: center))
        }
        let layer = CALayer()
        layer.contentsScale = scale
        layer.bounds = CGRect(x: 0, y: 0, width: 2 * reach, height: 2 * reach)
        layer.position = middle
        layer.contents = images[0]
        addLoop(to: layer, keyPath: "contents", values: images, closing: images[0], seconds: seconds, key: "contents")
        return layer
    }

    // Return the layer for a moving shape, drawn the way the row's style asks.
    func movingLayer(
        _ track: [Shape],
        seconds: Double
    ) -> CALayer {
        if style.bitmap {
            return bitmapLayer(track, seconds: seconds)
        } else if onlyTurns(track) {
            return turningLayer(track, seconds: seconds)
        }
        return morphingLayer(track, seconds: seconds)
    }

    // Return the layer for a still picture of the row, sent as a data URL.
    func pictureLayer(_ dataURL: String) -> CALayer {
        let encoded = dataURL[dataURL.index(after: dataURL.firstIndex(of: ",")!)...]
        let layer = CALayer()
        layer.frame = CGRect(origin: .zero, size: size)
        layer.contents = NSImage(data: Data(base64Encoded: String(encoded), options: .ignoreUnknownCharacters)!)
        layer.contentsGravity = .resize
        return layer
    }
}

// Hold one row's window, which stays on the Space it was first shown on.
final class Row {
    let window: NSWindow
    let root = CALayer()

    init() {
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1, height: 1),
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.backgroundColor = .clear
        window.isOpaque = false
        window.hasShadow = false
        window.ignoresMouseEvents = true
        // Match the behavior the row's canvases take in pin_canvases_to_spaces.lua, so the rings slide in with them.
        window.collectionBehavior = [.fullScreenAuxiliary, .stationary]
        window.contentView!.layer = root
        window.contentView!.wantsLayer = true
    }

    // Move the window to where hs.canvas has the row, converting its top-left screen origin to AppKit's bottom-left one.
    func place(_ update: RowUpdate) {
        let frame = update.frame
        window.level = NSWindow.Level(rawValue: update.level)
        window.setFrame(
            NSRect(
                x: frame.x,
                y: NSScreen.screens[0].frame.height - frame.y - frame.h,
                width: frame.w,
                height: frame.h
            ),
            display: false
        )
    }

    // Replace every ring, drawing at full size and shrinking the result by the row's scale as hs.canvas does.
    func draw(
        _ update: RowUpdate,
        moment: Moment
    ) {
        let painter = Painter(
            size: CGSize(width: update.frame.w / update.scale, height: update.frame.h / update.scale),
            scale: window.backingScaleFactor,
            style: update.style,
            moment: moment
        )
        let content = CALayer()
        content.anchorPoint = .zero
        content.bounds = CGRect(origin: .zero, size: painter.size)
        content.position = .zero
        content.setAffineTransform(CGAffineTransform(scaleX: update.scale, y: update.scale))
        for ring in update.rings {
            for layer in ring.layers {
                if let track = layer.track {
                    content.addSublayer(painter.movingLayer(track, seconds: ring.loopSeconds))
                } else if let picture = layer.picture {
                    content.addSublayer(painter.pictureLayer(picture))
                }
            }
        }
        root.sublayers = [content]
    }

    // Stop every loop on its current frame while `held`, then let them rejoin the clock.
    func hold(_ held: Bool) {
        if held == (root.speed == 0) {
            return
        }
        if held {
            root.timeOffset = root.convertTime(CACurrentMediaTime(), from: nil)
            root.speed = 0
        } else {
            root.speed = 1
            root.timeOffset = 0
        }
    }
}

var rows: [Int: Row] = [:]

// Return the row's window, replacing one stranded on another Space, which a quick swipe during its first showing can cause.
func shownRow(_ update: RowUpdate) -> Row {
    if let row = rows[update.id] {
        if !update.onScreen {
            return row
        } else if row.window.isOnActiveSpace {
            return row
        }
        row.window.close()
    }
    let row = Row()
    rows[update.id] = row
    return row
}

func apply(_ update: Update) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    for id in update.removed {
        rows.removeValue(forKey: id)?.window.close()
    }
    let moment = Moment.now()
    for rowUpdate in update.rows {
        let row = shownRow(rowUpdate)
        row.place(rowUpdate)
        row.draw(rowUpdate, moment: moment)
        if !row.window.isVisible {
            row.window.orderFrontRegardless()
        }
    }
    for row in rows.values {
        row.hold(update.held)
    }
    CATransaction.commit()
    CATransaction.flush()
    print(update.sequence)
    fflush(stdout)
}

// Read on a thread of its own, since a blocking read on the main one would stall the windows.
Thread.detachNewThread {
    while let line = readLine() {
        let update = try! JSONDecoder().decode(Update.self, from: Data(line.utf8))
        DispatchQueue.main.async {
            apply(update)
        }
    }
    exit(0)
}
app.run()
