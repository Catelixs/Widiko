import AppKit

// App icon: a desktop at dusk with four widgets on it. The result is Resources/AppIcon.icns.
func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

func draw() {
    let base = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
    NSGradient(colors: [color(0xFF9F7C), color(0xB565A7), color(0x33407F)])!.draw(in: base, angle: -65)

    func tile(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ fill: NSColor) {
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = color(0x101430, 0.35)
        shadow.shadowBlurRadius = 28
        shadow.shadowOffset = NSSize(width: 0, height: -10)
        shadow.set()
        fill.setFill()
        NSBezierPath(roundedRect: NSRect(x: x, y: y, width: width, height: height), xRadius: 62, yRadius: 62).fill()
        NSGraphicsContext.restoreGraphicsState()
    }
    func line(_ points: [NSPoint], _ width: CGFloat, _ paint: NSColor) {
        let path = NSBezierPath()
        path.move(to: points[0])
        points.dropFirst().forEach(path.line)
        path.lineWidth = width
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        paint.setStroke()
        path.stroke()
    }
    // Clock
    tile(210, 432, 382, 382, color(0xFFFFFF, 0.96))
    line([NSPoint(x: 401, y: 733), NSPoint(x: 401, y: 623), NSPoint(x: 481, y: 577)], 38, color(0x33407F))
    // Meter
    tile(632, 432, 182, 382, color(0x1B2350, 0.88))
    line([NSPoint(x: 723, y: 512), NSPoint(x: 723, y: 734)], 46, color(0xFFFFFF, 0.2))
    line([NSPoint(x: 723, y: 512), NSPoint(x: 723, y: 640)], 46, color(0x7CF0C0))
    // Text
    tile(210, 210, 604, 182, color(0xFFFFFF, 0.3))
    line([NSPoint(x: 290, y: 330), NSPoint(x: 640, y: 330)], 34, .white)
    line([NSPoint(x: 290, y: 270), NSPoint(x: 500, y: 270)], 34, color(0xFFFFFF, 0.65))
}

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = size * scale
        let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
                                     hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
        NSGraphicsContext.current?.cgContext.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
        draw()
        let name = "icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"
        try! image.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(name))
    }
}
