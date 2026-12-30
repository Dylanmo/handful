import AppKit
// Draws the app icon: a small hand of screenshots, the front one picked. usage: make <out.iconset>
let out = CommandLine.arguments[1]; try! FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
func c(_ h: UInt32, _ a: CGFloat = 1) -> NSColor { NSColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: a) }
func rr(_ r: NSRect, _ k: CGFloat) -> NSBezierPath { NSBezierPath(roundedRect: r, xRadius: k, yRadius: k) }
func draw() {   // on 1024 x 1024
    let base = rr(NSRect(x: 100, y: 100, width: 824, height: 824), 186)
    NSGraphicsContext.saveGraphicsState(); let sh = NSShadow(); sh.shadowColor = c(0, 0.28); sh.shadowBlurRadius = 24; sh.shadowOffset = NSSize(width: 0, height: -12); sh.set(); c(0x1B4ED8).setFill(); base.fill(); NSGraphicsContext.restoreGraphicsState()
    NSGradient(colors: [c(0x4C84FF), c(0x1B4ED8)])!.draw(in: base, angle: -90)
    func card(_ deg: CGFloat, _ dx: CGFloat, _ dy: CGFloat, _ inside: (NSRect) -> Void) {
        NSGraphicsContext.saveGraphicsState(); let t = NSAffineTransform(); t.translateX(by: 512 + dx, yBy: 500 + dy); t.rotate(byDegrees: deg); t.concat()
        let r = NSRect(x: -215, y: -150, width: 430, height: 300), s = NSShadow(); s.shadowColor = c(0x0A1F66, 0.45); s.shadowBlurRadius = 34; s.shadowOffset = NSSize(width: 0, height: -14)
        NSGraphicsContext.saveGraphicsState(); s.set(); NSColor.white.setFill(); rr(r, 40).fill(); NSGraphicsContext.restoreGraphicsState(); rr(r.insetBy(dx: 18, dy: 18), 26).addClip(); inside(r.insetBy(dx: 18, dy: 18)); NSGraphicsContext.restoreGraphicsState()
    }
    card(15, -70, 105) { c(0xFFC9A3).setFill(); $0.fill() }
    card(5, -20, 50) { c(0xBFD3FF).setFill(); $0.fill() }
    card(-6, 30, -25) { r in c(0xF1F4FB).setFill(); r.fill(); c(0xFF8A3D).setFill(); NSBezierPath(ovalIn: NSRect(x: r.maxX - 118, y: r.maxY - 112, width: 66, height: 66)).fill()
        let m = NSBezierPath(); m.move(to: NSPoint(x: r.minX, y: r.minY)); m.line(to: NSPoint(x: r.minX, y: r.minY + 70)); m.line(to: NSPoint(x: r.minX + 125, y: r.minY + 165)); m.line(to: NSPoint(x: r.minX + 225, y: r.minY + 80)); m.line(to: NSPoint(x: r.minX + 290, y: r.minY + 125)); m.line(to: NSPoint(x: r.maxX, y: r.minY + 55)); m.line(to: NSPoint(x: r.maxX, y: r.minY)); m.close(); c(0x3F6FE8).setFill(); m.fill() }
    let b = NSRect(x: 660, y: 250, width: 168, height: 168); NSColor.white.setFill(); rr(b.insetBy(dx: -16, dy: -16), 62).fill(); c(0x1B4ED8).setFill(); rr(b, 48).fill()
    let k = NSBezierPath(); k.move(to: NSPoint(x: b.minX + 45, y: b.minY + 84)); k.line(to: NSPoint(x: b.minX + 74, y: b.minY + 54)); k.line(to: NSPoint(x: b.minX + 124, y: b.minY + 116)); k.lineWidth = 21; k.lineCapStyle = .round; k.lineJoinStyle = .round; NSColor.white.setStroke(); k.stroke()
}
for p in [16, 32, 128, 256, 512] { for s in [1, 2] { let n = p * s
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState(); let g = NSGraphicsContext(bitmapImageRep: r)!; g.imageInterpolation = .high; NSGraphicsContext.current = g; let t = NSAffineTransform(); t.scale(by: CGFloat(n) / 1024); t.concat(); draw(); NSGraphicsContext.restoreGraphicsState()
    try! r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(out)/icon_\(p)x\(p)\(s == 2 ? "@2x" : "").png")) } }
