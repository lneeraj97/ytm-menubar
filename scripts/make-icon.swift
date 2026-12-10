// Draws AppIcon.icns: ytm-rs's smiley face in white on a red macOS rounded square.
// Run from the repo root: swift scripts/make-icon.swift
import AppKit

func png(_ size: Int) -> Data {
    let s = CGFloat(size) / 1024
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    ctx.scaleBy(x: s, y: s)

    // Apple's icon grid: an 824 pt body on a 1024 canvas, with a soft shadow.
    let body = NSRect(x: 100, y: 100, width: 824, height: 824)
    let shape = NSBezierPath(roundedRect: body, xRadius: 185, yRadius: 185)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: NSColor.black.withAlphaComponent(0.3).cgColor)
    NSColor.white.setFill()
    shape.fill()
    ctx.restoreGState()
    NSGradient(starting: NSColor(srgbRed: 1, green: 0.3, blue: 0.27, alpha: 1),
               ending: NSColor(srgbRed: 0.85, green: 0, blue: 0.05, alpha: 1))!.draw(in: shape, angle: -90)

    // ytm-rs's smiley face, in white.
    NSColor.white.set()
    NSBezierPath(ovalIn: NSRect(x: 335, y: 520, width: 100, height: 100)).fill()
    NSBezierPath(ovalIn: NSRect(x: 589, y: 520, width: 100, height: 100)).fill()
    let smile = NSBezierPath()
    smile.appendArc(withCenter: NSPoint(x: 512, y: 460), radius: 170, startAngle: 200, endAngle: 340)
    smile.lineWidth = 62
    smile.lineCapStyle = .round
    smile.stroke()

    NSGraphicsContext.current = nil
    return rep.representation(using: .png, properties: [:])!
}

let set = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: set)
try! FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try! png(base).write(to: set.appendingPathComponent("icon_\(base)x\(base).png"))
    try! png(base * 2).write(to: set.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", set.path, "-o", "AppIcon.icns"]
try! p.run()
p.waitUntilExit()
print("AppIcon.icns")
