// TrueDrive · Copyright (c) 2026 vladimorrr · PolyForm Noncommercial 1.0.0
// Renders Resources/AppIcon.icns from code (no binary design files needed).
// Usage: swift scripts/make-icon.swift
import AppKit

func render(_ px: Int) -> Data {
    let s = CGFloat(px)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext

    // macOS icon grid: 824/1024 body with soft shadow.
    let inset = s * 0.0977
    let body = CGRect(x: inset, y: inset * 1.1, width: s - inset * 2, height: s - inset * 2)
    let radius = body.width * 0.225
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.012), blur: s * 0.03, color: NSColor.black.withAlphaComponent(0.25).cgColor)
    let bodyPath = CGPath(roundedRect: body, cornerWidth: radius, cornerHeight: radius, transform: nil)
    ctx.addPath(bodyPath)
    ctx.setFillColor(NSColor.white.cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(bodyPath)
    ctx.clip()
    let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                          colors: [NSColor(srgbRed: 0.45, green: 0.74, blue: 1.0, alpha: 1).cgColor,
                                   NSColor(srgbRed: 0.17, green: 0.47, blue: 0.94, alpha: 1).cgColor] as CFArray,
                          locations: [0, 1])!
    ctx.drawLinearGradient(grad, start: CGPoint(x: body.minX, y: body.maxY), end: CGPoint(x: body.maxX, y: body.minY), options: [])

    // Drive body.
    let dw = body.width * 0.62, dh = body.height * 0.40
    let drive = CGRect(x: body.midX - dw / 2, y: body.midY - dh / 2 - body.height * 0.02, width: dw, height: dh)
    let dpath = CGPath(roundedRect: drive, cornerWidth: dh * 0.2, cornerHeight: dh * 0.2, transform: nil)
    ctx.addPath(dpath)
    ctx.setFillColor(NSColor.white.withAlphaComponent(0.96).cgColor)
    ctx.fillPath()

    // Status LED.
    let led = CGRect(x: drive.maxX - dh * 0.32, y: drive.minY + dh * 0.17, width: dh * 0.13, height: dh * 0.13)
    ctx.setFillColor(NSColor(srgbRed: 0.20, green: 0.78, blue: 0.45, alpha: 1).cgColor)
    ctx.fillEllipse(in: led)

    // Health pulse across the drive.
    let y0 = drive.midY + dh * 0.06
    let x0 = drive.minX + dw * 0.10, x1 = drive.maxX - dw * 0.10
    let w = x1 - x0
    let pts: [CGPoint] = [
        CGPoint(x: x0, y: y0), CGPoint(x: x0 + w * 0.30, y: y0), CGPoint(x: x0 + w * 0.38, y: y0 + dh * 0.22),
        CGPoint(x: x0 + w * 0.48, y: y0 - dh * 0.30), CGPoint(x: x0 + w * 0.58, y: y0 + dh * 0.12),
        CGPoint(x: x0 + w * 0.64, y: y0), CGPoint(x: x1, y: y0),
    ]
    ctx.setStrokeColor(NSColor(srgbRed: 0.17, green: 0.47, blue: 0.94, alpha: 1).cgColor)
    ctx.setLineWidth(max(1, s * 0.028))
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.addLines(between: pts)
    ctx.strokePath()
    ctx.restoreGState()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let iconset = root.appendingPathComponent(".build/AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try render(base).write(to: iconset.appendingPathComponent("icon_\(base)x\(base).png"))
    try render(base * 2).write(to: iconset.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
try FileManager.default.createDirectory(at: root.appendingPathComponent("docs/images"), withIntermediateDirectories: true)
try render(256).write(to: root.appendingPathComponent("docs/images/icon.png"))
print(iconset.path)
