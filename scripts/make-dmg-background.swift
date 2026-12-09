// TrueDrive · Copyright (c) 2026 vladimorrr · PolyForm Noncommercial 1.0.0
// Renders the installer window background (1x and 2x) for the DMG.
// Usage: swift scripts/make-dmg-background.swift <out-dir>
import AppKit

let W: CGFloat = 640, H: CGFloat = 400
let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".build/dmg")
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

func color(_ hex: UInt32, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}

func render(scale: CGFloat) -> Data {
    let px = Int(W * scale), py = Int(H * scale)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: py, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: W, height: H)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext

    // Soft light background with a light-blue glow.
    color(0xF6F9FD).setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
    let glow = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                          colors: [color(0x58A6FF, 0.18).cgColor, color(0x58A6FF, 0).cgColor] as CFArray, locations: [0, 1])!
    ctx.drawRadialGradient(glow, startCenter: CGPoint(x: W / 2, y: H - 40), startRadius: 0,
                           endCenter: CGPoint(x: W / 2, y: H - 40), endRadius: 360, options: [])

    // Logo mark.
    let mark = NSRect(x: W / 2 - 92, y: H - 78, width: 34, height: 34)
    let path = NSBezierPath(roundedRect: mark, xRadius: 8.5, yRadius: 8.5)
    NSGradient(colors: [color(0x6CB4FF), color(0x2F7FF0)])!.draw(in: path, angle: -45)
    let pulse = NSBezierPath()
    let y0 = mark.midY
    let xs: [(CGFloat, CGFloat)] = [(0.18, 0), (0.40, 0), (0.47, 0.22), (0.55, -0.28), (0.63, 0.12), (0.68, 0), (0.82, 0)]
    for (i, p) in xs.enumerated() {
        let pt = NSPoint(x: mark.minX + mark.width * p.0, y: y0 + mark.height * p.1)
        i == 0 ? pulse.move(to: pt) : pulse.line(to: pt)
    }
    pulse.lineWidth = 2.4; pulse.lineCapStyle = .round; pulse.lineJoinStyle = .round
    NSColor.white.setStroke(); pulse.stroke()

    // Title.
    let title = NSAttributedString(string: "TrueDrive", attributes: [
        .font: NSFont.systemFont(ofSize: 28, weight: .bold), .foregroundColor: color(0x1B2330)])
    title.draw(at: NSPoint(x: mark.maxX + 12, y: H - 79))
    let sub = NSAttributedString(string: "Drive health  ·  Fake check  ·  Speed test  ·  Surface scan", attributes: [
        .font: NSFont.systemFont(ofSize: 12, weight: .medium), .foregroundColor: color(0x6B7686)])
    sub.draw(at: NSPoint(x: (W - sub.size().width) / 2, y: H - 108))

    // Arrow between the app (x 170) and Applications (x 470); icons sit at y = 200 from top.
    let ay = H - 205
    let arrow = NSBezierPath()
    arrow.move(to: NSPoint(x: 258, y: ay)); arrow.line(to: NSPoint(x: 376, y: ay))
    arrow.lineWidth = 3; arrow.lineCapStyle = .round
    color(0x58A6FF).setStroke(); arrow.stroke()
    let head = NSBezierPath()
    head.move(to: NSPoint(x: 364, y: ay + 10)); head.line(to: NSPoint(x: 380, y: ay)); head.line(to: NSPoint(x: 364, y: ay - 10))
    head.lineWidth = 3; head.lineCapStyle = .round; head.lineJoinStyle = .round; head.stroke()

    let hint = NSAttributedString(string: "Drag TrueDrive into Applications", attributes: [
        .font: NSFont.systemFont(ofSize: 13, weight: .semibold), .foregroundColor: color(0x2F7FF0)])
    hint.draw(at: NSPoint(x: (W - hint.size().width) / 2, y: 74))
    let foot = NSAttributedString(string: "Free for personal use  ·  github.com/vladimorrr/TrueDrive", attributes: [
        .font: NSFont.systemFont(ofSize: 10.5), .foregroundColor: color(0x98A2B0)])
    foot.draw(at: NSPoint(x: (W - foot.size().width) / 2, y: 30))

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

try render(scale: 1).write(to: out.appendingPathComponent("background.png"))
try render(scale: 2).write(to: out.appendingPathComponent("background@2x.png"))
print(out.path)
