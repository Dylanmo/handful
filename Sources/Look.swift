import AppKit
import ImageIO

/// "Built in": T3's own sizes and colours, light and dark.
enum Look {
    private static func pair(_ l: UInt32, _ la: CGFloat = 1, _ d: UInt32, _ da: CGFloat = 1) -> NSColor {
        func c(_ h: UInt32, _ a: CGFloat) -> NSColor { NSColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: a) }
        return NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? c(d, da) : c(l, la) }
    }
    static let blue = pair(0x1B4ED8, 1, 0x346BF1, 1)
    static let card = pair(0xFFFFFF, 1, 0x121212, 1)
    static let wash = pair(0xFFFFFF, 0.86, 0x121212, 0.86)     // over the blur
    static let line = pair(0x000000, 0.10, 0xFFFFFF, 0.13)
    static let ink = pair(0x18181B, 1, 0xF5F5F5, 1)
    static let soft = pair(0x6B6B76, 1, 0xA3A3A3, 1)
    static let hover = pair(0xEBEBED, 1, 0x262626, 1)
    static let focus = pair(0x18181B, 0.45, 0xF5F5F5, 0.5)
    static let blank = pair(0xEBEBED, 1, 0x1F1F1F, 1)
    static let mark = NSColor(srgbRed: 1, green: 0.23, blue: 0.19, alpha: 1)      // the numbered boxes, the same in light and dark
    static let tint = pair(0xE6ECFC, 1, 0x1C2745, 1), link = pair(0x1B4ED8, 1, 0x9DB8FF, 1)
    static let win = pair(0xF4F4F6, 1, 0x1C1C1F, 1), group = pair(0xFFFFFF, 1, 0x28282C, 1), press = pair(0xE9E9ED, 1, 0x3A3A40, 1), stage = pair(0xDFE8FF, 1, 0x141C38, 1)      // the settings window
    static let done = pair(0x18794E, 1, 0x5FD0A0, 1)
    static let badge = pair(0x000000, 0.66, 0x2A2A2A, 0.86)

    static func text(_ s: String, _ size: CGFloat = 13, _ w: NSFont.Weight = .regular, _ c: NSColor = Look.ink) -> NSAttributedString {
        NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: size, weight: w), .foregroundColor: c])
    }
    static func round(_ r: NSRect, _ radius: CGFloat) -> NSBezierPath { NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius) }
    /// Only the top corners round: the strip grows out of the message box. For a flipped view.
    static func drawer(_ r: NSRect, _ k: CGFloat, closed: Bool) -> NSBezierPath {
        let p = NSBezierPath(); p.move(to: NSPoint(x: r.minX, y: r.maxY)); p.line(to: NSPoint(x: r.minX, y: r.minY + k))
        p.appendArc(from: NSPoint(x: r.minX, y: r.minY), to: NSPoint(x: r.minX + k, y: r.minY), radius: k)
        p.line(to: NSPoint(x: r.maxX - k, y: r.minY)); p.appendArc(from: NSPoint(x: r.maxX, y: r.minY), to: NSPoint(x: r.maxX, y: r.minY + k), radius: k)
        p.line(to: NSPoint(x: r.maxX, y: r.maxY)); if closed { p.close() }
        return p
    }
    static func centre(_ a: NSAttributedString, in r: NSRect) { let s = a.size(); a.draw(at: NSPoint(x: r.midX - s.width / 2, y: r.midY - s.height / 2)) }
}

enum Thumbs {
    private static let cache = NSCache<NSString, NSImage>(), sizes = NSCache<NSString, NSValue>()
    private static let work = DispatchQueue(label: "handful.thumbs", qos: .userInitiated, attributes: .concurrent)
    /// A screenshot that you change in Markup keeps its name. So the moment it was last saved belongs to the key.
    private static func key(_ url: URL, _ side: Int = 0) -> NSString { var s = stat(); stat(url.path, &s); return "\(url.path)#\(side)#\(s.st_mtimespec.tv_sec).\(s.st_mtimespec.tv_nsec)#\(s.st_size)" as NSString }
    static func load(_ url: URL, side: Int) -> NSImage? {
        let key = key(url, side)
        if let i = cache.object(forKey: key) { return i }
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: side, kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary) else { return nil }
        let img = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        cache.setObject(img, forKey: key)
        return img
    }
    /// Only when it was loaded before. Then it is there from the first moment, without a grey flash.
    static func ready(_ url: URL, side: Int) -> NSImage? { cache.object(forKey: key(url, side)) }
    static func fetch(_ url: URL, side: Int, done: @escaping (NSImage?) -> Void) {
        work.async { let i = load(url, side: side); DispatchQueue.main.async { done(i) } }
    }
    /// Size in pixels, from the first bytes of the file. Nil when iCloud still has to bring it to this Mac.
    static func pixels(_ url: URL) -> NSSize? {
        let key = key(url); if let v = sizes.object(forKey: key) { return v.sizeValue }
        let r = try? url.resourceValues(forKeys: [.isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey])
        if r?.isUbiquitousItem == true, r?.ubiquitousItemDownloadingStatus == .notDownloaded { return nil }
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil), let p = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = p[kCGImagePropertyPixelWidth] as? Double, let h = p[kCGImagePropertyPixelHeight] as? Double, w > 0, h > 0 else { return nil }
        let turned = (p[kCGImagePropertyOrientation] as? Int ?? 1) > 4, s = turned ? NSSize(width: h, height: w) : NSSize(width: w, height: h)
        sizes.setObject(NSValue(size: s), forKey: key)
        return s
    }
    /// So the strip opens at once.
    static func warm(_ shots: [Shot]) { work.async { for s in shots.prefix(16) where pixels(s.url) != nil { _ = load(s.url, side: Card.side) } } }
}
