// Draw a benchmark row's moving rings with Core Animation, so the render server runs their loops and this process does nothing per frame.
// Read every ring's sampled frames from the JSON file show_space_position_webview.lua writes, so each ring looks like the live dots.
// Turn an arc that only turns with a rotation; animate anything else through its sampled shapes and colors.
// Flip every ring through bitmaps of its frames instead when the spec asks, to weigh the render server's shape drawing apart from its compositing.
//
// Usage:
//     show_space_position_core_animation <spec.json>

import AppKit
import QuartzCore

struct Spec: Decodable {
    let stepped: Bool
    let bitmap: Bool
    let capped: Bool
    let framesPerSecond: Double
    let frame: Rect
    let level: Int
    let screenHeight: Double
    let still: String?
    let rings: [Ring]
}

struct Rect: Decodable {
    let x: Double
    let y: Double
    let w: Double
    let h: Double
}

struct Ring: Decodable {
    let loopSeconds: Double
    let tracks: [[Shape]]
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

let data = try! Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
let spec = try! JSONDecoder().decode(Spec.self, from: data)

let app = NSApplication.shared
app.setActivationPolicy(.accessory)

// Place the window as hs.canvas places the row, converting its top-left screen origin to AppKit's bottom-left one.
let window = NSWindow(
    contentRect: NSRect(
        x: spec.frame.x,
        y: spec.screenHeight - spec.frame.y - spec.frame.h,
        width: spec.frame.w,
        height: spec.frame.h
    ),
    styleMask: .borderless,
    backing: .buffered,
    defer: false
)
window.level = NSWindow.Level(rawValue: spec.level)
window.backgroundColor = .clear
window.isOpaque = false
window.hasShadow = false
window.ignoresMouseEvents = true
window.collectionBehavior = [.canJoinAllSpaces, .stationary]

let root = CALayer()
root.frame = CGRect(x: 0, y: 0, width: spec.frame.w, height: spec.frame.h)
window.contentView!.layer = root
window.contentView!.wantsLayer = true

// Return hs.canvas's point (`x`, `y`), measured down from the row's top, in the layers' space, measured up from its bottom.
func point(
    x: Double,
    y: Double
) -> CGPoint {
    return CGPoint(x: x, y: spec.frame.h - y)
}
let scale = NSScreen.main!.backingScaleFactor

// Return an sRGB color from [red, green, blue, alpha], or nil for a paint the shape leaves off.
func color(_ rgba: [Double]?) -> CGColor? {
    guard let rgba = rgba else {
        return nil
    }
    return CGColor(srgbRed: rgba[0], green: rgba[1], blue: rgba[2], alpha: rgba[3])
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
        } else if shape.endAngle! - shape.startAngle! != first.endAngle! - first.startAngle! {
            return false
        }
    }
    return true
}

// Return an animation looping `keyPath` through `values` over `seconds`, held per value when stepped or eased toward `closing`, the next loop's first value, when smooth.
func loop(
    keyPath: String,
    values: [Any],
    closing: Any,
    seconds: Double
) -> CAKeyframeAnimation {
    let animation = CAKeyframeAnimation(keyPath: keyPath)
    var keyTimes: [NSNumber] = []
    for index in 0...values.count {
        keyTimes.append(NSNumber(value: Double(index) / Double(values.count)))
    }
    if spec.stepped {
        animation.values = values
        animation.calculationMode = .discrete
    } else {
        animation.values = values + [closing]
        animation.calculationMode = .linear
    }
    animation.keyTimes = keyTimes
    animation.duration = seconds
    animation.repeatCount = .infinity
    if spec.capped {
        let rate = Float(spec.framesPerSecond)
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
    layer.add(loop(keyPath: "transform.rotation.z", values: turns, closing: -turned * .pi / 180, seconds: seconds), forKey: "turn")
    return layer
}

// Return the layer for any other moving shape, animated through each frame's outline, stroke width and colors.
func morphingLayer(
    _ track: [Shape],
    seconds: Double
) -> CALayer {
    let first = track[0]
    let layer = shapeLayer(first)
    layer.frame = root.bounds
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
    layer.add(loop(keyPath: "path", values: paths, closing: paths[0], seconds: seconds), forKey: "path")
    layer.add(loop(keyPath: "lineWidth", values: widths, closing: widths[0], seconds: seconds), forKey: "lineWidth")
    layer.add(loop(keyPath: "strokeColor", values: strokes, closing: strokes[0], seconds: seconds), forKey: "strokeColor")
    layer.add(loop(keyPath: "fillColor", values: fills, closing: fills[0], seconds: seconds), forKey: "fillColor")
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
    layer.add(loop(keyPath: "contents", values: images, closing: images[0], seconds: seconds), forKey: "contents")
    return layer
}

for ring in spec.rings {
    for track in ring.tracks {
        if spec.bitmap {
            root.addSublayer(bitmapLayer(track, seconds: ring.loopSeconds))
        } else if onlyTurns(track) {
            root.addSublayer(turningLayer(track, seconds: ring.loopSeconds))
        } else {
            root.addSublayer(morphingLayer(track, seconds: ring.loopSeconds))
        }
    }
}

// Lay the moving rings' still parts over them, as the live motion canvas stacks them.
if let still = spec.still {
    let layer = CALayer()
    layer.frame = root.bounds
    layer.contents = NSImage(contentsOfFile: still)
    layer.contentsGravity = .resize
    root.addSublayer(layer)
}

window.orderFrontRegardless()
app.run()
