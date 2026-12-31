import AppKit
import ImageIO
import UniformTypeIdentifiers

struct Shot: Equatable {
    let url: URL
    let date: Date
    let bytes: Int
    let fromClipboard: Bool
}

struct Group: Equatable {
    var title: String
    var shots: [Shot]      // newest first
    var burst: Bool
}

enum Limits {              // T3 Code 0.1.18: per image and per message
    static let image = 10 * 1024 * 1024
    static let message = 80 * 1024 * 1024
}

/// Knows which screenshots exist: the Mac's own screenshot folder (read only) and Handful's clipboard folder.
final class Store {
    static let burstGap: TimeInterval = 180
    static let newFor: TimeInterval = 1800     // half an hour: a screenshot goes into a chat within minutes, or not at all
    static let shown = 40

    /// Read each time: you can change the folder while Handful runs.
    var savedFolder: URL { fixedFolder ?? Self.screenshotFolder { CFPreferencesCopyAppValue($0 as CFString, "com.apple.screencapture" as CFString) as? String } }
    private let fixedFolder: URL?
    let clipFolder: URL
    let keptFolder: URL
    private let defaults: UserDefaults

    init(savedFolder: URL? = nil, base: URL? = nil, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let home = FileManager.default.homeDirectoryForCurrentUser
        fixedFolder = savedFolder
        let b = base ?? home.appendingPathComponent("Library/Application Support/Handful")
        clipFolder = b.appendingPathComponent("Clipboard")
        keptFolder = b.appendingPathComponent("Kept")
        make()
    }
    private func make() { for f in [clipFolder, keptFolder] { try? FileManager.default.createDirectory(at: f, withIntermediateDirectories: true) } }

    /// Where your Mac saves screenshots. Newer macOS writes "location-screenshot", older only "location". Neither set: the Desktop.
    static func screenshotFolder(_ setting: (String) -> String?) -> URL {
        let set = ["location-screenshot", "location"].lazy.compactMap(setting).first { !$0.isEmpty }
        return URL(fileURLWithPath: ((set ?? "~/Desktop") as NSString).expandingTildeInPath)
    }

    /// Newest first, by the time the file was made. Never by name: a Thai calendar puts 2569 in the name.
    func recent() -> [Shot] {
        let all = list(savedFolder, clip: false) + list(clipFolder, clip: true) + list(keptFolder, clip: true)
        return Array(all.sorted { $0.date > $1.date }.prefix(Self.shown))
    }

    /// macOS can say no to the Desktop, Documents or iCloud. An empty list then does not mean that there are no screenshots.
    var blocked: Bool { do { _ = try FileManager.default.contentsOfDirectory(atPath: savedFolder.path); return false } catch { return (error as NSError).code == NSFileReadNoPermissionError } }

    /// macOS marks its own screenshots. On the Desktop (the standard place) other pictures lie around too, so there only marked ones count.
    static func marked(_ u: URL) -> Bool { getxattr(u.path, "com.apple.metadata:kMDItemIsScreenCapture", nil, 0, 0, 0) > 0 }

    /// May go into a chat without you seeing it first: a real screenshot, or one from Handful's own folder.
    static func sure(_ s: Shot) -> Bool { s.fromClipboard || marked(s.url) }

    private func list(_ folder: URL, clip: Bool) -> [Shot] {
        let onlyMarked = !clip && folder.lastPathComponent == "Desktop"
        let keys: Set<URLResourceKey> = [.creationDateKey, .fileSizeKey]
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)) ?? []
        return files.compactMap { u in
            guard ["png", "jpg", "jpeg", "heic", "webp"].contains(u.pathExtension.lowercased()),
                  let v = try? u.resourceValues(forKeys: keys), let d = v.creationDate, v.fileSize != 0, !onlyMarked || Self.marked(u) else { return nil }      // empty: still being written, or broken
            return Shot(url: u, date: d, bytes: v.fileSize ?? 0, fromClipboard: clip)
        }
    }

    // MARK: Clipboard pictures

    static func stamp(_ d: Date) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        return f.string(from: d)
    }

    @discardableResult
    func saveClipboard(png: Data, at date: Date = Date()) -> URL? {
        // The same picture copied again: one is enough, it only becomes the newest again.
        if let l = list(clipFolder, clip: true).max(by: { $0.date < $1.date }), l.bytes == png.count, (try? Data(contentsOf: l.url)) == png {
            try? FileManager.default.setAttributes([.creationDate: date], ofItemAtPath: l.url.path); forget(l); return l.url
        }
        let name = "Clipboard \(Self.stamp(date))"; make()      // a cleaner app may have taken the folder
        var u = clipFolder.appendingPathComponent(name + ".png"), n = 2
        while FileManager.default.fileExists(atPath: u.path) { u = clipFolder.appendingPathComponent("\(name) \(n).png"); n += 1 }
        do { try png.write(to: u, options: .atomic); return u } catch { NSLog("Handful: could not save clipboard picture: \(error)"); return nil }
    }

    /// Handful's own pictures: copied, or taken with one of its shortcuts. Not the kept ones.
    func own() -> (count: Int, bytes: Int) { let l = list(clipFolder, clip: true); return (l.count, l.reduce(0) { $0 + $1.bytes }) }
    /// All of them to the Trash. Gives back how many stayed behind.
    @discardableResult
    func emptyOwn(remove: (URL) -> Bool = { (try? FileManager.default.trashItem(at: $0, resultingItemURL: nil)) != nil }) -> Int { list(clipFolder, clip: true).filter { !remove($0.url) }.count }

    /// Older than you chose in Settings (2 days): to the Trash. Saved screenshots and kept ones are never touched.
    @discardableResult
    func tidy(now: Date = Date(), remove: (URL) -> Void = { try? FileManager.default.trashItem(at: $0, resultingItemURL: nil) }) -> Int {
        let old = list(clipFolder, clip: true).filter { now.timeIntervalSince($0.date) > Double(Choices(defaults).days) * 86400 }
        old.forEach { remove($0.url) }
        return old.count
    }
    /// The smaller copies are only needed while T3 reads them. After an hour they go, or a private picture would stay there for ever.
    @discardableResult
    static func tidyCopies(_ cache: URL, now: Date = Date(), except: [URL] = []) -> Int {
        let names = Set(except.map(\.lastPathComponent))
        let old = ((try? FileManager.default.contentsOfDirectory(at: cache, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []).filter { now.timeIntervalSince((try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? now) > 3600 && !names.contains($0.lastPathComponent) }
        old.forEach { try? FileManager.default.removeItem(at: $0) }; return old.count
    }

    /// Gives back the same picture at its new place.
    @discardableResult
    func keep(_ s: Shot) -> Shot? {
        guard inFolder(s, clipFolder) else { return nil }; make()
        let to = keptFolder.appendingPathComponent(s.url.lastPathComponent)
        guard (try? FileManager.default.moveItem(at: s.url, to: to)) != nil else { return nil }
        return Shot(url: to, date: s.date, bytes: s.bytes, fromClipboard: true)
    }
    func isKept(_ s: Shot) -> Bool { inFolder(s, keptFolder) }
    private func inFolder(_ s: Shot, _ f: URL) -> Bool { s.url.deletingLastPathComponent().resolvingSymlinksInPath().path == f.resolvingSymlinksInPath().path }

    // MARK: Used marks

    func usedIn(_ s: Shot) -> String? { (defaults.dictionary(forKey: "used") as? [String: String])?[s.url.lastPathComponent] }
    func markUsed(_ shots: [Shot], app: String) {
        var u = (defaults.dictionary(forKey: "used") as? [String: String]) ?? [:]
        if u.count > 400 { let live = Set(recent().map(\.url.lastPathComponent)); u = u.filter { live.contains($0.key) } }
        shots.forEach { u[$0.url.lastPathComponent] = app }
        defaults.set(u, forKey: "used")
    }

    private func forget(_ s: Shot) { if var u = defaults.dictionary(forKey: "used"), u.removeValue(forKey: s.url.lastPathComponent) != nil { defaults.set(u, forKey: "used") } }

    /// New is what you took since the last one you used, and not longer than half an hour ago. Newest first, just like the list that goes in.
    static func fresh(_ shots: [Shot], now: Date = Date(), used: (Shot) -> Bool) -> [Shot] { Array(shots.prefix { !used($0) && now.timeIntervalSince($0.date) < newFor }) }

    /// Which of these did you paste in T3 yourself? T3 keeps every picture from a chat in a folder on this Mac, unchanged. Handful looks at the size first and only then compares the two files.
    static let t3Pictures = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".t3/userdata/attachments")
    /// Copies are the ones with boxes, and the smaller ones: named after the screenshot, with something between brackets behind it.
    static func pasted(_ shots: [Shot], in folder: URL, copies: URL? = nil) -> [Shot] {
        guard !shots.isEmpty else { return [] }
        let made = copies.flatMap { try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: [.fileSizeKey]) } ?? []
        let looks = shots.map { s in [(s.url, s.bytes)] + made.filter { $0.lastPathComponent.hasPrefix(base(s.url) + " (") }.map { ($0, (try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? -1) } }
        let sizes = Set(looks.flatMap { $0.map(\.1) }), keys: Set<URLResourceKey> = [.creationDateKey, .fileSizeKey]
        let files = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)) ?? []).compactMap { u -> (URL, Int, Date)? in
            guard let v = try? u.resourceValues(forKeys: keys), let n = v.fileSize, sizes.contains(n), let d = v.creationDate else { return nil }; return (u, n, d) }
        return zip(shots, looks).filter { s, look in look.contains { mine in files.contains { $0.1 == mine.1 && $0.2 >= s.date.addingTimeInterval(-2) && FileManager.default.contentsEqual(atPath: $0.0.path, andPath: mine.0.path) } } }.map(\.0)
    }

    // MARK: Groups

    static func groups(_ shots: [Shot], now: Date = Date(), calendar: Calendar = .current) -> [Group] {
        var clusters: [[Shot]] = []
        for s in shots {
            if let last = clusters.last?.last, last.date.timeIntervalSince(s.date) < burstGap { clusters[clusters.count - 1].append(s) }
            else { clusters.append([s]) }
        }
        let time = DateFormatter(); time.locale = Locale(identifier: "en_GB"); time.timeZone = calendar.timeZone; time.dateFormat = "HH:mm"
        let day = DateFormatter(); day.locale = Locale(identifier: "en_GB"); day.calendar = Calendar(identifier: .gregorian); day.timeZone = calendar.timeZone; day.dateFormat = "EEE d MMM"
        func name(_ d: Date, single: Bool) -> String {
            let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: d), to: calendar.startOfDay(for: now)).day ?? 0
            if days > 0 { return days == 1 ? "Yesterday" : day.string(from: d) }
            if single, now.timeIntervalSince(d) < 600 { return "Just now" }
            let h = calendar.component(.hour, from: d); return h < 12 ? "This morning" : h < 18 ? "This afternoon" : "This evening"
        }
        var out: [Group] = []
        for c in clusters {
            let label = name(c[0].date, single: c.count == 1), today = calendar.isDate(c[0].date, inSameDayAs: now)
            if c.count > 1 { out.append(Group(title: (today ? "" : label + " ") + time.string(from: c[c.count - 1].date), shots: c, burst: true)) }
            else if let l = out.last, !l.burst, l.title == label { out[out.count - 1].shots += c }
            else { out.append(Group(title: label, shots: c, burst: false)) }
        }
        return out
    }

    // MARK: Fit T3's limits

    /// Files as they are. Only a picture that is too big for this app (T3: 10 MB, or 80 MB together), or a HEIC, gets a copy.
    static func fitted(_ shots: [Shot], for app: ChatApp = .t3, cache: URL) -> [URL] {
        var urls = (app.cuts ? Parts.split(shots, for: app, cache: cache) : shots).map { s -> URL in
            // macOS can save screenshots as HEIC. Not every chat app reads those, so they go as PNG or JPEG, in full size when that fits
            if ["heic", "heif"].contains(s.url.pathExtension.lowercased()), let p = Thumbs.pixels(s.url) { return smaller(s.url, cache: cache, sides: [Int(max(p.width, p.height)), 3840, 2560], most: app.image) }
            return s.bytes > app.image ? smaller(s.url, cache: cache, most: app.image) : s.url
        }
        func size(_ u: URL) -> Int { (try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0 }
        if urls.map(size).reduce(0, +) > app.message {
            urls = urls.map { size($0) > 1_000_000 ? smaller($0, cache: cache, sides: [2560], jpegOnly: true) : $0 }
        }
        return urls
    }
    /// The start of the name of a copy. A name may be 255 bytes long, and " (2 boxes)" still has to fit behind it.
    static func base(_ u: URL) -> String { var n = u.deletingPathExtension().lastPathComponent; while n.utf8.count > 200 { n.removeLast() }; return n }

    static func smaller(_ url: URL, cache: URL, sides: [Int] = [3840, 2560], jpegOnly: Bool = false, most: Int = Limits.image) -> URL {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return url }
        try? FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        let base = Self.base(url)
        for side in sides {
            let opt: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: side, kCGImageSourceCreateThumbnailWithTransform: true]
            guard let img = CGImageSourceCreateThumbnailAtIndex(src, 0, opt as CFDictionary) else { continue }
            for (type, ext) in jpegOnly ? [(UTType.jpeg, "jpg")] : [(UTType.png, "png"), (UTType.jpeg, "jpg")] {
                let out = cache.appendingPathComponent("\(base) (\(side)).\(ext)")
                guard let dst = CGImageDestinationCreateWithURL(out as CFURL, type.identifier as CFString, 1, nil) else { continue }
                CGImageDestinationAddImage(dst, img, [kCGImageDestinationLossyCompressionQuality: 0.88] as CFDictionary)
                if CGImageDestinationFinalize(dst), let n = try? out.resourceValues(forKeys: [.fileSizeKey]).fileSize, n <= most { return out }
            }
        }
        return url
    }
}
