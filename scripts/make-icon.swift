// Draws the app icon into an .iconset folder for iconutil.
// Usage: swift scripts/make-icon.swift <out.iconset>
import AppKit

let output = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.iconset")
try? FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 0xff) / 255, green: CGFloat(hex >> 8 & 0xff) / 255,
            blue: CGFloat(hex & 0xff) / 255, alpha: alpha)
}

func fill(_ path: NSBezierPath, top: UInt32, bottom: UInt32) {
    let bounds = path.bounds
    NSGraphicsContext.saveGraphicsState()
    path.addClip()
    NSGradient(starting: color(top), ending: color(bottom))?
        .draw(from: NSPoint(x: bounds.minX, y: bounds.minY), to: NSPoint(x: bounds.minX, y: bounds.maxY), options: [])
    NSGraphicsContext.restoreGraphicsState()
}

func rounded(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ radius: CGFloat) -> NSBezierPath {
    NSBezierPath(roundedRect: NSRect(x: x, y: y, width: width, height: height), xRadius: radius, yRadius: radius)
}

// Drawn on a 1024 grid with y pointing down, scaled to each size.
func draw(in size: CGFloat, context: CGContext) {
    let s = size / 1024
    context.translateBy(x: 0, y: size)
    context.scaleBy(x: s, y: -s)

    fill(rounded(100, 100, 824, 824, 185), top: 0xd9633b, bottom: 0xb8461f)

    let shadow = NSShadow()
    shadow.shadowColor = color(0x4a1606, 0.35)
    shadow.shadowOffset = NSSize(width: 0, height: -18 * s)
    shadow.shadowBlurRadius = 44 * s
    NSGraphicsContext.saveGraphicsState()
    shadow.set()
    context.beginTransparencyLayer(auxiliaryInfo: nil)

    let neck = NSBezierPath()
    neck.move(to: NSPoint(x: 462, y: 700))
    neck.line(to: NSPoint(x: 562, y: 700))
    neck.line(to: NSPoint(x: 576, y: 790))
    neck.line(to: NSPoint(x: 448, y: 790))
    neck.close()
    fill(neck, top: 0x8f8b84, bottom: 0xc9c5bd)
    fill(rounded(372, 782, 280, 30, 15), top: 0xe4e0d8, bottom: 0xa9a49b)

    color(0x16181b).setFill()
    rounded(210, 240, 604, 454, 34).fill()
    fill(rounded(232, 262, 560, 410, 10), top: 0x20252a, bottom: 0x121416)

    // The sun: blocky pixels on the left, smooth on the right.
    let center = NSPoint(x: 512, y: 467)
    let radius: CGFloat = 150
    let cell: CGFloat = 38
    let sun = NSBezierPath()
    var y = center.y - cell / 2 - cell * 4
    while y < center.y + cell / 2 + cell * 4 {
        var x = center.x - cell * 5
        while x < center.x {
            if hypot(x + cell / 2 - center.x, y + cell / 2 - center.y) < radius {
                sun.append(rounded(x + 3, y + 3, cell - 6, cell - 6, 4))
            }
            x += cell
        }
        y += cell
    }
    let half = NSBezierPath()
    half.move(to: NSPoint(x: center.x, y: center.y - radius))
    half.appendArc(withCenter: center, radius: radius, startAngle: -90, endAngle: 90)
    half.close()
    sun.append(half)
    fill(sun, top: 0xffe2a8, bottom: 0xf3b860)

    context.endTransparencyLayer()
    NSGraphicsContext.restoreGraphicsState()
}

func png(pixels: Int) -> Data? {
    guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                                     bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                     colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
          let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    draw(in: CGFloat(pixels), context: context.cgContext)
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = scale == 1 ? "icon_\(points)x\(points).png" : "icon_\(points)x\(points)@2x.png"
        try png(pixels: points * scale)?.write(to: output.appending(path: name))
    }
}
