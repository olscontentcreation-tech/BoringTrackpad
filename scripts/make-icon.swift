// Draws the BoringTrackpad app icon into an .iconset folder.
// Usage: make-icon <output.iconset>
import AppKit

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

func withShadow(_ shadowColor: NSColor, blur: CGFloat, offsetY: CGFloat = 0, _ draw: () -> Void) {
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = shadowColor
    shadow.shadowBlurRadius = blur
    shadow.shadowOffset = NSSize(width: 0, height: offsetY)
    shadow.set()
    draw()
    NSGraphicsContext.restoreGraphicsState()
}

func symbol(_ name: String, size: CGFloat, at center: NSPoint, tint: NSColor) {
    let config = NSImage.SymbolConfiguration(pointSize: size, weight: .bold)
        .applying(NSImage.SymbolConfiguration(paletteColors: [tint]))
    guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
        .withSymbolConfiguration(config) else { return }
    let rect = NSRect(x: center.x - image.size.width / 2, y: center.y - image.size.height / 2,
                      width: image.size.width, height: image.size.height)
    image.draw(in: rect)
}

/// One edge slider: a frosted track with a glowing fill and a knob on top.
func slider(x: CGFloat, fraction: CGFloat, colors: [NSColor], glow: NSColor, u: CGFloat) {
    let track = NSRect(x: x * u, y: 330 * u, width: 46 * u, height: 364 * u)
    let trackPath = NSBezierPath(roundedRect: track, xRadius: 23 * u, yRadius: 23 * u)
    color(0xFFFFFF, 0.18).setFill()
    trackPath.fill()

    let fill = NSRect(x: track.minX, y: track.minY, width: track.width, height: track.height * fraction)
    let fillPath = NSBezierPath(roundedRect: fill, xRadius: 23 * u, yRadius: 23 * u)
    withShadow(glow.withAlphaComponent(0.9), blur: 36 * u) {
        NSGradient(colors: colors)!.draw(in: fillPath, angle: 90)
    }

    let knob = NSRect(x: track.midX - 40 * u, y: fill.maxY - 40 * u, width: 80 * u, height: 80 * u)
    withShadow(color(0x000000, 0.35), blur: 18 * u, offsetY: -6 * u) {
        NSColor.white.setFill()
        NSBezierPath(ovalIn: knob).fill()
    }
}

func render(_ pixels: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let u = CGFloat(pixels) / 1024

    // Squircle body on Apple's icon grid (824 pt inside a 1024 canvas).
    let body = NSRect(x: 100 * u, y: 100 * u, width: 824 * u, height: 824 * u)
    let bodyPath = NSBezierPath(roundedRect: body, xRadius: 185 * u, yRadius: 185 * u)
    withShadow(color(0x000000, 0.35), blur: 24 * u, offsetY: -10 * u) {
        color(0x2A1E8F).setFill()
        bodyPath.fill()
    }
    NSGradient(colors: [color(0x2E2BC4), color(0x6A3CF0), color(0xB44CE6)])!.draw(in: bodyPath, angle: 60)

    // Soft sheen across the top half.
    NSGraphicsContext.saveGraphicsState()
    bodyPath.addClip()
    let sheen = NSBezierPath(ovalIn: NSRect(x: -80 * u, y: 560 * u, width: 1184 * u, height: 700 * u))
    NSGradient(colors: [color(0xFFFFFF, 0.22), color(0xFFFFFF, 0)])!.draw(in: sheen, angle: -90)
    NSGraphicsContext.restoreGraphicsState()

    // The glass trackpad.
    let pad = NSRect(x: 212 * u, y: 290 * u, width: 600 * u, height: 444 * u)
    let padPath = NSBezierPath(roundedRect: pad, xRadius: 56 * u, yRadius: 56 * u)
    withShadow(color(0x10063A, 0.45), blur: 40 * u, offsetY: -14 * u) {
        color(0xFFFFFF, 0.14).setFill()
        padPath.fill()
    }
    NSGradient(colors: [color(0xFFFFFF, 0.16), color(0xFFFFFF, 0.04)])!.draw(in: padPath, angle: -90)
    color(0xFFFFFF, 0.6).setStroke()
    padPath.lineWidth = 5 * u
    padPath.stroke()

    // Brightness on the left, volume on the right.
    slider(x: 252, fraction: 0.5, colors: [color(0xFF8A00), color(0xFFD23F)], glow: color(0xFFB020), u: u)
    slider(x: 726, fraction: 0.78, colors: [color(0x1E90FF), color(0x5EF0FF)], glow: color(0x38C8FF), u: u)

    // Glyphs under the pad.
    symbol("sun.max.fill", size: 70 * u, at: NSPoint(x: 275 * u, y: 200 * u), tint: color(0xFFFFFF, 0.92))
    symbol("speaker.wave.2.fill", size: 66 * u, at: NSPoint(x: 749 * u, y: 200 * u), tint: color(0xFFFFFF, 0.92))

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let output = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try render(base).write(to: output.appendingPathComponent("icon_\(base)x\(base).png"))
    try render(base * 2).write(to: output.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
