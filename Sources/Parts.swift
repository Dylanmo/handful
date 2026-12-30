import AppKit
import ImageIO
import UniformTypeIdentifiers

/// A very long picture, like a whole web page, goes in parts that can still be read.
/// Claude makes every picture at most 2576 pixels on its long side before it looks at it (help page, 30 Dec 2026),
/// so a page of 900 by 30,000 would arrive 77 pixels wide.
enum Parts {
    static let from = 5200, slim = 3       // only when Claude would make it less than half as big (long side over 5200) and it is more than 3 times as long as it is wide
    static let side = 2500, overlap = 100, most = 15, edge = 7900      // the overlap keeps a line that is cut in one part whole in the next

    /// Where each part starts and how long they are, along the long side. Nil: the picture can go as it is.
    static func cuts(_ w: Int, _ h: Int) -> (starts: [Int], length: Int)? {
        let long = max(w, h), short = min(w, h)
        guard long > from, long > slim * short else { return nil }
        func count(_ length: Int) -> Int { (long - overlap + length - overlap - 1) / (length - overlap) }
        var n = min(count(side), most)
        var length = (long + (n - 1) * overlap + n - 1) / n
        if length > edge { n = count(edge); length = (long + (n - 1) * overlap + n - 1) / n }      // no app takes more than 8000
        return ((0..<n).map { min($0 * (length - overlap), long - length) }, length)
    }

    /// The parts as files, top to bottom or left to right. Nil when it does not need cutting, or could not be done.
    static func of(_ url: URL, cache: URL) -> [URL]? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil), let p = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = p[kCGImagePropertyPixelWidth] as? Int, let h = p[kCGImagePropertyPixelHeight] as? Int, p[kCGImagePropertyOrientation] as? Int ?? 1 == 1,
              let c = cuts(w, h), let whole = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        try? FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        let base = Store.base(url), out = c.starts.enumerated().compactMap { i, at -> URL? in
            let to = cache.appendingPathComponent("\(base) (part \(i + 1) of \(c.starts.count)).png")
            guard let img = whole.cropping(to: h > w ? CGRect(x: 0, y: at, width: w, height: c.length) : CGRect(x: at, y: 0, width: c.length, height: h)),
                  let dst = CGImageDestinationCreateWithURL(to as CFURL, UTType.png.identifier as CFString, 1, nil) else { return nil }
            CGImageDestinationAddImage(dst, img, nil); return CGImageDestinationFinalize(dst) ? to : nil
        }
        return out.count == c.starts.count ? out : nil      // never half a page
    }

    /// The same list with each long picture replaced by its parts, as long as all of it still fits in one message.
    static func split(_ shots: [Shot], for app: ChatApp, cache: URL) -> [Shot] {
        var room = app.files.map { max(0, $0 - shots.count) } ?? Int.max
        return shots.flatMap { s -> [Shot] in
            guard let px = Thumbs.pixels(s.url), let c = cuts(Int(px.width), Int(px.height)), c.starts.count - 1 <= room, let files = of(s.url, cache: cache) else { return [s] }
            room -= files.count - 1
            return files.map { Shot(url: $0, date: s.date, bytes: (try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0, fromClipboard: s.fromClipboard) }
        }
    }
}
