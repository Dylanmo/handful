import AppKit
import ImageIO
import UniformTypeIdentifiers

/// Numbered boxes on a picture, to point at something. Only boxes: no arrows, text or colours.
/// A box is a part of the picture, from 0 to 1, counted from the top left. The screenshot itself never changes: a copy gets the boxes.
enum Marks {
    static let least: CGFloat = 8      // smaller is a slip of the hand

    static func box(_ a: NSPoint, _ b: NSPoint, in r: NSRect) -> CGRect? {
        func put(_ p: NSPoint) -> NSPoint { NSPoint(x: min(max(p.x, r.minX), r.maxX), y: min(max(p.y, r.minY), r.maxY)) }
        let a = put(a), b = put(b), w = abs(a.x - b.x), h = abs(a.y - b.y)
        guard w >= least, h >= least else { return nil }
        return CGRect(x: (min(a.x, b.x) - r.minX) / r.width, y: (min(a.y, b.y) - r.minY) / r.height, width: w / r.width, height: h / r.height)
    }
    static func place(_ b: CGRect, in r: NSRect) -> NSRect { NSRect(x: r.minX + b.minX * r.width, y: r.minY + b.minY * r.height, width: b.width * r.width, height: b.height * r.height) }
    /// The number stands above its box. No room there: below it, and otherwise inside. Never outside the picture.
    static func label(_ f: NSRect, _ z: NSSize, _ u: CGFloat, in r: NSRect) -> NSRect {
        let up = f.minY - z.height - 3 * u, down = f.maxY + 3 * u, y = up >= r.minY ? up : down + z.height <= r.maxY ? down : f.minY + 4 * u
        let x = up >= r.minY || down + z.height <= r.maxY ? f.minX - 2 * u : f.minX + 4 * u
        return NSRect(x: min(max(x, r.minX + 2 * u), max(r.minX, r.maxX - z.width - 2 * u)), y: y, width: z.width, height: z.height)
    }
    /// For a flipped view or picture. `u` is one point on the screen.
    static func draw(_ boxes: [CGRect], in r: NSRect, _ u: CGFloat = 1) {
        for b in boxes {
            let f = place(b, in: r), p = Look.round(f, min(5 * u, f.width / 3, f.height / 3))
            NSColor.white.setStroke(); p.lineWidth = 6 * u; p.stroke(); Look.mark.setStroke(); p.lineWidth = 3 * u; p.stroke()
        }
        for (i, b) in boxes.enumerated() {      // the numbers last, so no other box runs over them
            let t = Look.text("\(i + 1)", 13 * u, .bold, .white), l = label(place(b, in: r), NSSize(width: max(22 * u, t.size().width + 12 * u), height: 22 * u), u, in: r)
            NSColor.white.setFill(); Look.round(l.insetBy(dx: -1.5 * u, dy: -1.5 * u), 7.5 * u).fill(); Look.mark.setFill(); Look.round(l, 6 * u).fill(); Look.centre(t, in: l)
        }
    }
    static func name(_ n: Int) -> String { n == 1 ? "1 box" : "\(n) boxes" }
    /// A copy with the boxes, in full size, as sharp as you saw them. Nil when the picture cannot be read.
    static func copy(_ s: Shot, _ boxes: [CGRect], to folder: URL) -> Shot? {
        guard !boxes.isEmpty, let px = Thumbs.pixels(s.url), let src = CGImageSourceCreateWithURL(s.url as CFURL, nil),
              let img = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: max(px.width, px.height), kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary) else { return nil }
        let w = img.width, h = img.height, own = img.colorSpace.flatMap { $0.model == .rgb && $0.supportsOutput ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: own, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h)); c.translateBy(x: 0, y: CGFloat(h)); c.scaleBy(x: 1, y: -1)
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: true)
        draw(boxes, in: NSRect(x: 0, y: 0, width: w, height: h), max(1, CGFloat(min(max(w, h), 2 * min(w, h))) / 1100))      // a very long page: by its short side, or the number covers it
       ; NSGraphicsContext.restoreGraphicsState()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let to = folder.appendingPathComponent("\(Store.base(s.url)) (\(name(boxes.count))).png")
        guard let out = c.makeImage(), let d = CGImageDestinationCreateWithURL(to as CFURL, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(d, out, nil); guard CGImageDestinationFinalize(d) else { return nil }
        return Shot(url: to, date: s.date, bytes: (try? FileManager.default.attributesOfItem(atPath: to.path)[.size] as? Int) ?? 0, fromClipboard: s.fromClipboard)
    }
}

/// The big picture above the strip. Drag over it to draw a box.
final class Preview: Plate {
    let shot: Shot, picture: NSRect
    private weak var strip: Strip?
    private let image: NSImage, foot = Flipped()
    private var from: NSPoint?, to: NSPoint?
    private static func label(_ s: String) -> NSTextField { let l = NSTextField(labelWithAttributedString: Look.text(s, 13, .regular, Look.soft)); l.sizeToFit(); return l }

    private static let how = "Drag to draw a box"
    private static func facts(_ s: Shot, _ image: NSImage, _ strip: Strip?) -> String {
        let px = Thumbs.pixels(s.url) ?? image.size, host = strip?.host
        return "\(Card.clock(s.date)), \(Int(px.width)) × \(Int(px.height)), \(!s.fromClipboard ? "saved" : host?.kept(s) ?? false ? "kept" : host.map { "in the Trash after \($0.daysText)" } ?? "copied")"
    }

    init?(_ s: Shot, strip: Strip?, room: NSSize) {
        guard let img = Thumbs.load(s.url, side: 2400) else { return nil }
        let k = min((room.width - 20) / img.size.width, (room.height - 54) / img.size.height, 1), z = NSSize(width: max(1, (img.size.width * k).rounded()), height: max(1, (img.size.height * k).rounded()))
        let w = max(z.width + 20, 410, ceil(Self.label(Self.facts(s, img, strip)).frame.width + Self.label(Self.how).frame.width) + 54)      // both texts stand under it, also under a narrow one
        shot = s; self.strip = strip; image = img; picture = NSRect(x: ((w - z.width) / 2).rounded(), y: 10, width: z.width, height: z.height)
        super.init(NSSize(width: w, height: z.height + 54), radius: 14)
        foot.frame = NSRect(x: 10, y: picture.maxY + 7, width: w - 20, height: 30); addSubview(foot)
        addTrackingArea(NSTrackingArea(rect: picture, options: [.mouseEnteredAndExited, .cursorUpdate, .activeAlways], owner: self)); refresh()
    }
    required init?(coder: NSCoder) { nil }
    private var boxes: [CGRect] { strip?.boxes[shot.url] ?? [] }

    func refresh() {
        needsDisplay = true; foot.subviews.forEach { $0.removeFromSuperview() }
        let n = boxes.count
        let a = Self.label(n > 0 ? "⌫ removes the last box" : Self.facts(shot, image, strip)); a.setFrameOrigin(NSPoint(x: 2, y: (30 - a.frame.height) / 2)); foot.addSubview(a)
        guard let s = strip else { return }
        let b: NSView = n > 0 ? Pill(s.addsShown(n), hot: true) { [weak self] in self?.strip?.addShown() } : Self.label(Self.how)
        b.setFrameOrigin(NSPoint(x: foot.frame.width - b.frame.width - (n > 0 ? 0 : 2), y: (30 - b.frame.height) / 2)); foot.addSubview(b)
    }
    override func draw(_ r: NSRect) {
        super.draw(r); NSGraphicsContext.saveGraphicsState(); Look.round(picture, 7).addClip()
        image.draw(in: picture, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue])
        Marks.draw(boxes + [from.flatMap { a in to.flatMap { Marks.box(a, $0, in: picture) } }].compactMap { $0 }, in: picture); NSGraphicsContext.restoreGraphicsState()
        Look.line.setStroke(); Look.round(picture.insetBy(dx: -0.5, dy: -0.5), 7.5).stroke()
    }
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func mouseEntered(with e: NSEvent) { NSCursor.crosshair.set() }
    override func cursorUpdate(with e: NSEvent) { NSCursor.crosshair.set() }
    override func mouseExited(with e: NSEvent) { NSCursor.arrow.set() }
    override func mouseDown(with e: NSEvent) { let p = convert(e.locationInWindow, from: nil); from = picture.insetBy(dx: -10, dy: -10).contains(p) ? p : nil; to = nil }
    override func mouseDragged(with e: NSEvent) { guard from != nil else { return }; to = convert(e.locationInWindow, from: nil); needsDisplay = true }
    override func mouseUp(with e: NSEvent) {
        let b = from.flatMap { a in to.flatMap { Marks.box(a, $0, in: picture) } }; from = nil; to = nil; needsDisplay = true
        if let b { strip?.mark(shot, b) }
    }
}
