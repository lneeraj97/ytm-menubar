// Draws AppIcon.icns: ytm-rs's red smiley under a menu bar, on a dark macOS
// rounded square. Run from the repo root: swift scripts/make-icon.swift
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
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: NSColor.black.withAlphaComponent(0.35).cgColor)
    NSColor(srgbRed: 0.13, green: 0.13, blue: 0.14, alpha: 1).setFill()
    shape.fill()
    ctx.restoreGState()
    NSGradient(starting: NSColor(srgbRed: 0.22, green: 0.22, blue: 0.24, alpha: 1),
               ending: NSColor(srgbRed: 0.09, green: 0.09, blue: 0.10, alpha: 1))!.draw(in: shape, angle: -90)

    // A menu bar along the top, with ytm-rs's mark as its item.
    let red = NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)
    ctx.saveGState()
    shape.addClip()
    NSColor.white.withAlphaComponent(0.88).setFill()
    NSRect(x: 100, y: 800, width: 824, height: 124).fill()
    ctx.restoreGState()
    red.setFill()
    NSBezierPath(roundedRect: NSRect(x: 700, y: 836, width: 80, height: 54), xRadius: 14, yRadius: 14).fill()

    // ytm-rs's smiley below it, as the popup.
    NSBezierPath(roundedRect: NSRect(x: 232, y: 230, width: 560, height: 420), xRadius: 110, yRadius: 110).fill()
    NSColor.white.set()
    NSBezierPath(ovalIn: NSRect(x: 370, y: 480, width: 76, height: 76)).fill()
    NSBezierPath(ovalIn: NSRect(x: 578, y: 480, width: 76, height: 76)).fill()
    let smile = NSBezierPath()
    smile.appendArc(withCenter: NSPoint(x: 512, y: 430), radius: 130, startAngle: 200, endAngle: 340)
    smile.lineWidth = 48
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
