// TrueDrive · Copyright (c) 2026 vladimorrr · PolyForm Noncommercial 1.0.0
// Turns raw 2x UI renders into README images: macOS window chrome (rounded
// corners, traffic lights, hairline border, soft shadow) on a transparent canvas.
//
//   swift scripts/frame-screenshot.swift frame <in.png> <out.png> [dark]
//   swift scripts/frame-screenshot.swift pair  <left.png> <right.png> <out.png> <W> <H> [leftDark] [rightDark]
import AppKit

let pad: CGFloat = 36       // points of transparent margin around a window (room for the shadow)
let radius: CGFloat = 12

func load(_ p: String) -> NSBitmapImageRep {
    guard let d = FileManager.default.contents(atPath: p), let r = NSBitmapImageRep(data: d) else { fatalError("can't read \(p)") }
    return r
}

/// Draws one framed window with its content's top-left at `origin` (points, flipped=false coords).
func drawWindow(_ rep: NSBitmapImageRep, in rect: NSRect, dark: Bool, ctx: CGContext) {
    let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 30, color: NSColor.black.withAlphaComponent(dark ? 0.45 : 0.22).cgColor)
    ctx.addPath(path); ctx.setFillColor(NSColor.black.cgColor); ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(path); ctx.clip()
    rep.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: [.interpolation: NSImageInterpolation.high])
    // Traffic lights (macOS positions: centers 20/40/60 pt from the left, 20 pt from the top at 1x window scale).
    let s = rect.width / CGFloat(rep.size.width)
    let colors: [(UInt32, UInt32)] = [(0xFF5F57, 0xE2463F), (0xFEBC2E, 0xDEA123), (0x28C840, 0x1AAB29)]
    for (i, c) in colors.enumerated() {
        let cx = rect.minX + (20 + CGFloat(i) * 20) * s, cy = rect.maxY - 20 * s, r = 6 * s
        let dot = CGRect(x: cx - r, y: cy - r, width: 2 * r, height: 2 * r)
        ctx.setFillColor(NSColor(hex: c.0).cgColor); ctx.fillEllipse(in: dot)
        ctx.setStrokeColor(NSColor(hex: c.1).cgColor); ctx.setLineWidth(0.5 * s); ctx.strokeEllipse(in: dot.insetBy(dx: 0.25 * s, dy: 0.25 * s))
    }
    ctx.restoreGState()

    ctx.addPath(path)
    ctx.setStrokeColor((dark ? NSColor.white.withAlphaComponent(0.14) : NSColor.black.withAlphaComponent(0.14)).cgColor)
    ctx.setLineWidth(1)
    ctx.strokePath()
}

extension NSColor {
    convenience init(hex: UInt32) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

func canvas(_ size: NSSize, _ draw: (CGContext) -> Void) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2),
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = size
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    draw(NSGraphicsContext.current!.cgContext)
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let a = CommandLine.arguments
switch a.count > 1 ? a[1] : "" {
case "frame":
    let rep = load(a[2])
    let w = rep.size.width, h = rep.size.height
    let data = canvas(NSSize(width: w + 2 * pad, height: h + 2 * pad)) { ctx in
        drawWindow(rep, in: NSRect(x: pad, y: pad, width: w, height: h), dark: a.count > 4 && a[4] == "dark", ctx: ctx)
    }
    try! data.write(to: URL(fileURLWithPath: a[3]))
case "pair":
    let l = load(a[2]), r = load(a[3])
    let W = CGFloat(Double(a[5])!), H = CGFloat(Double(a[6])!)
    let scale = min(1, (H - 2 * pad) / l.size.height)
    let ww = l.size.width * scale, wh = l.size.height * scale
    let gap: CGFloat = 56
    let x0 = (W - (2 * ww + gap)) / 2, y0 = (H - wh) / 2
    let data = canvas(NSSize(width: W, height: H)) { ctx in
        drawWindow(l, in: NSRect(x: x0, y: y0, width: ww, height: wh), dark: a.count > 7 && a[7] == "dark", ctx: ctx)
        drawWindow(r, in: NSRect(x: x0 + ww + gap, y: y0, width: ww, height: wh), dark: a.count > 8 && a[8] == "dark", ctx: ctx)
    }
    try! data.write(to: URL(fileURLWithPath: a[4]))
default:
    print("usage: frame <in> <out> [dark] | pair <l> <r> <out> <W> <H> [dark] [dark]")
}
