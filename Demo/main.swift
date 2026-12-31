import AppKit
import SwiftUI

// Draws the pictures in docs/ : the moving one, the strip in light and dark, the permission window and the picture for shared links.
// The strip is the real one. The screenshots in it are made up, and the chat window around it is only a drawing.
final class Host: StripHost {
    var pastes = true, peeking = false, readsFolder = true
    func paste(_ s: [Shot]) {}; func copy(_ s: [Shot]) {}; func dropped(_ s: [Shot]) {}; func files(for s: [Shot]) -> [URL] { s.map(\.url) }
    func peek(_ s: Shot?) {}; func close() {}; func usedIn(_ s: Shot) -> String? { s.url.lastPathComponent == "report.png" ? "T3" : nil }; func kept(_ s: Shot) -> Bool { false }; var daysText: String { "2 days" }
    func menu(for s: Shot) -> NSMenu { NSMenu() }; func showKeys() {}; func showSettings() {}
}
func rgb(_ h: UInt32) -> NSColor { NSColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: 1) }
func fill(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ c: UInt32, _ r: CGFloat = 0) { rgb(c).setFill(); NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: r, yRadius: r).fill() }
func words(_ s: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ c: UInt32, _ w: NSFont.Weight = .semibold, mono: Bool = false) {
    NSAttributedString(string: s, attributes: [.font: mono ? NSFont.monospacedSystemFont(ofSize: size, weight: w) : NSFont.systemFont(ofSize: size, weight: w), .foregroundColor: rgb(c)]).draw(at: NSPoint(x: x, y: y))
}
/// A flipped picture of w x h points, written as PNG in plain sRGB.
func png(_ w: CGFloat, _ h: CGFloat, scale: CGFloat = 1, _ draw: @escaping () -> Void) -> Data {
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(w * scale), pixelsHigh: Int(h * scale), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .calibratedRGB, bytesPerRow: 0, bitsPerPixel: 0)!.retagging(with: .sRGB)!
    r.size = NSSize(width: w, height: h); let g = NSGraphicsContext(bitmapImageRep: r)!
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: g.cgContext, flipped: true)
    g.cgContext.translateBy(x: 0, y: h); g.cgContext.scaleBy(x: 1, y: -1); draw(); NSGraphicsContext.restoreGraphicsState()
    return r.representation(using: .png, properties: [:])!
}

// MARK: Made-up screenshots

let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("handful-demo-\(getpid())"), out = URL(fileURLWithPath: CommandLine.arguments[1])
let now = Calendar.current.date(bySettingHour: 10, minute: 14, second: 0, of: Date())!
func phone(_ title: String, _ top: UInt32, _ body: @escaping () -> Void) -> (CGFloat, CGFloat, () -> Void) { (390, 780, { fill(0, 0, 390, 780, 0xFFFFFF); fill(0, 0, 390, 190, top); words(title, 30, 90, 58, 0xFFFFFF, .bold); body() }) }
let samples: [(String, Double, (CGFloat, CGFloat, () -> Void))] = [
    ("signup", 1, (1120, 700, {
        fill(0, 0, 1120, 700, 0xF1F5F9); fill(0, 0, 1120, 90, 0x0F172A); words("Garden shop", 40, 18, 44, 0xFFFFFF)
        fill(270, 150, 580, 480, 0xFFFFFF, 24); words("Sign up", 320, 180, 64, 0x0F172A, .bold); fill(320, 290, 480, 74, 0xE2E8F0, 12); fill(320, 390, 480, 74, 0xFECACA, 12); words("Not valid", 340, 398, 46, 0xB91C1C); fill(320, 500, 480, 84, 0x16A34A, 14) })),
    ("phone1", 5, phone("Cart", 0x7C3AED) { for i in 0..<4 { let y = 230 + CGFloat(i) * 125; fill(30, y, 100, 100, 0xDDD6FE, 14); fill(150, y + 16, 210, 26, 0x94A3B8, 8); fill(150, y + 58, 120, 26, 0xCBD5E1, 8) } }),
    ("phone2", 5.4, phone("Pay", 0xEA580C) { fill(30, 230, 330, 200, 0xFED7AA, 20); words("€ 24", 60, 270, 88, 0x7C2D12, .bold); fill(30, 470, 330, 60, 0xE2E8F0, 12); fill(30, 640, 330, 90, 0xEA580C, 18) }),
    ("phone3", 5.8, phone("Oops", 0xDC2626) { words("!", 160, 230, 260, 0xDC2626, .heavy); fill(60, 570, 270, 28, 0xCBD5E1, 8); fill(90, 620, 210, 28, 0xCBD5E1, 8) }),
    ("terminal", 48, (1300, 420, { fill(0, 0, 1300, 420, 0x111827); words("$ npm test", 130, 30, 74, 0x86EFAC, .medium, mono: true); words("1 failed: cart", 130, 150, 74, 0xFCA5A5, .medium, mono: true); words("41 passed", 130, 270, 74, 0xD1D5DB, .medium, mono: true) })),
    ("report", 95, (1000, 700, { fill(0, 0, 1000, 700, 0xFFFFFF); words("Visitors", 330, 40, 74, 0x0F172A, .bold); for (i, h) in [180, 260, 220, 340, 300, 430].enumerated() { fill(70 + CGFloat(i) * 148, 640 - CGFloat(h), 104, CGFloat(h), i == 5 ? 0x0891B2 : 0xA5F3FC, 10) } })),
    ("map", 1300, (900, 700, { fill(0, 0, 900, 700, 0xDCFCE7); fill(0, 300, 900, 70, 0xFFFFFF); fill(380, 0, 70, 700, 0xFFFFFF); fill(520, 430, 300, 200, 0x93C5FD, 40); fill(120, 90, 180, 140, 0x86EFAC, 24); rgb(0xDC2626).setFill(); NSBezierPath(ovalIn: NSRect(x: 360, y: 280, width: 110, height: 110)).fill() })),
    ("notes", 1420, (820, 700, { fill(0, 0, 820, 700, 0xFEF9C3); words("To do", 60, 50, 90, 0x713F12, .bold); for i in 0..<4 { fill(60, 220 + CGFloat(i) * 105, 56, 56, 0xFACC15, 12); fill(150, 232 + CGFloat(i) * 105, 520 - CGFloat(i) * 70, 32, 0xD6D3D1, 10) } }))
]
_ = NSApplication.shared
try! FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true); try! FileManager.default.createDirectory(at: out.appendingPathComponent("frames"), withIntermediateDirectories: true)
let shots: [Shot] = samples.map { name, minutes, p in
    let u = tmp.appendingPathComponent(name + ".png"), d = now.addingTimeInterval(-minutes * 60); try! png(p.0, p.1, p.2).write(to: u)
    return Shot(url: u, date: d, bytes: 1, fromClipboard: true)
}
let host = Host()
func strip(_ w: CGFloat, _ picked: [Int]) -> Strip { let s = Strip(width: w, host: host, loadNow: true); s.docked = true; s.show(shots, now: now); picked.forEach { s.toggle(shots[$0]) }; return s }

/// Draws a view, with everything in it, twice as sharp.
func save(_ v: NSView, _ file: String, dark: Bool = false) {
    let win = Panel(size: v.frame.size); win.appearance = NSAppearance(named: dark ? .darkAqua : .aqua); win.contentView = v; v.layoutSubtreeIfNeeded()
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(v.bounds.width * 2), pixelsHigh: Int(v.bounds.height * 2), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .calibratedRGB, bytesPerRow: 0, bitsPerPixel: 0)!.retagging(with: .sRGB)!
    r.size = v.bounds.size; v.cacheDisplay(in: v.bounds, to: r); try! r.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent(file))
}

// MARK: The scene

/// A chat window that belongs to no app: two messages and a box to type in. The strip grows out of that box.
final class Scene: NSView {
    static let size = NSSize(width: 860, height: 430), box = NSRect(x: 60, y: 318, width: 740, height: 84), tall = NSRect(x: 60, y: 238, width: 740, height: 164)
    let keys: [String], up: CGFloat, added: [Int]
    override var isFlipped: Bool { true }
    init(keys: [String] = [], picked: [Int] = [], up: CGFloat = 0, added: [Int] = []) {
        self.keys = keys; self.up = up; self.added = added; super.init(frame: NSRect(origin: .zero, size: Self.size))
        guard up > 0 else { return }
        let b = Self.box, clip = NSView(frame: NSRect(x: b.minX + App.inset, y: b.minY + 1 - Strip.height, width: b.width - 2 * App.inset, height: Strip.height)); clip.clipsToBounds = true
        let s = strip(clip.frame.width, picked); s.setFrameOrigin(NSPoint(x: 0, y: -Strip.height * (1 - up))); clip.addSubview(s); addSubview(clip)
    }
    required init?(coder: NSCoder) { nil }
    override func draw(_ r: NSRect) {
        fill(0, 0, bounds.width, bounds.height, 0xF4F4F5)
        fill(566, 28, 234, 46, 0xE4E4E7, 14); words("The shop breaks when I pay.", 586, 41, 15, 0x27272A, .regular)
        words("Happy to look. Can you show me what you see?", 62, 98, 15, 0x3F3F46, .regular)
        let b = added.isEmpty ? Self.box : Self.tall
        fill(b.minX, b.minY, b.width, b.height, 0xFFFFFF, 18); rgb(0xD4D4D8).setStroke(); NSBezierPath(roundedRect: b.insetBy(dx: 0.5, dy: 0.5), xRadius: 17.5, yRadius: 17.5).stroke()
        var x = b.minX + 18
        for i in added {
            let k = Card.shape(Thumbs.pixels(shots[i].url)), f = NSRect(x: x, y: b.minY + 16, width: k.width, height: k.height)
            NSGraphicsContext.saveGraphicsState(); NSBezierPath(roundedRect: f, xRadius: 8, yRadius: 8).addClip(); NSImage(contentsOf: shots[i].url)?.draw(in: f, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil); NSGraphicsContext.restoreGraphicsState()
            rgb(0xD4D4D8).setStroke(); NSBezierPath(roundedRect: f.insetBy(dx: -0.5, dy: -0.5), xRadius: 8.5, yRadius: 8.5).stroke(); x = f.maxX + 10
        }
        words("Here it is:", b.minX + 18, b.maxY - 66, 15, 0x18181B, .regular); fill(b.minX + 91, b.maxY - 65, 1.5, 19, 0x18181B)
        fill(b.maxX - 46, b.maxY - 44, 30, 30, 0x18181B, 15); let a = Look.text("↑", 16, .bold, .white); Look.centre(a, in: NSRect(x: b.maxX - 46, y: b.maxY - 44, width: 30, height: 30))
        // The keys that are pressed right now
        let w = keys.map { max(46, Look.text($0, 21, .semibold).size().width + 26) }
        for (i, k) in keys.enumerated() {
            let c = NSRect(x: bounds.maxX - 60 - w[i...].reduce(0, +) - CGFloat(keys.count - 1 - i) * 8, y: 92, width: w[i], height: 46)
            fill(c.minX, c.minY + 3, c.width, c.height, 0xA1A1AA, 10); fill(c.minX, c.minY, c.width, c.height, 0x18181B, 10); Look.centre(Look.text(k, 21, .semibold, .white), in: c)
        }
    }
}

// MARK: Everything in docs/

// The film: picture and how long it stays, in seconds. The strip opens faster in the app (0.18 s) than you can follow in a film.
var film: [(Scene, Double)] = [(Scene(), 1.3), (Scene(keys: ["⌥", "S"]), 0.35)]
for i in 1...5 { film.append((Scene(keys: ["⌥", "S"], up: 1 - pow(1 - CGFloat(i) / 5, 2)), 0.05)) }
film += [(Scene(keys: ["⌥", "S"], up: 1), 0.7), (Scene(up: 1), 0.5), (Scene(keys: ["A"], picked: [0], up: 1), 0.75), (Scene(keys: ["D"], picked: [0, 2], up: 1), 0.6), (Scene(keys: ["F"], picked: [0, 2, 3], up: 1), 0.6),
         (Scene(picked: [0, 2, 3], up: 1), 0.7), (Scene(keys: ["↩"], picked: [0, 2, 3], up: 1), 0.45), (Scene(keys: ["↩"], added: [0, 2, 3]), 0.4), (Scene(added: [0, 2, 3]), 2.4)]
var list = ""
for (i, f) in film.enumerated() { let n = String(format: "frames/%02d.png", i); save(f.0, n); list += "file '\(n)'\nduration \(f.1)\n" }
list += "file '\(String(format: "frames/%02d.png", film.count - 1))'\n"; try! list.write(to: out.appendingPathComponent("film.txt"), atomically: true, encoding: .utf8)

for dark in [false, true] { save(strip(860, [0, 2, 3]), "strip-\(dark ? "dark" : "light").png", dark: dark) }
// The steps for the permission, as they stand next to System Settings on macOS 27.3
Res.more = ["Resources", "Icon"].map { URL(fileURLWithPath: $0) }
let desk = SelfTest.Desk("docs", here: [.t3]), model = desk.app.model; model.era = .perApp; model.version = OperatingSystemVersion(majorVersion: 27, minorVersion: 3, patchVersion: 0); model.look(now: true)
let card = NSHostingView(rootView: CardView(m: model) {}), frame = NSWindow(contentRect: NSRect(origin: .zero, size: card.fittingSize), styleMask: [.borderless], backing: .buffered, defer: false)
frame.isReleasedWhenClosed = false; frame.appearance = NSAppearance(named: .aqua); frame.contentView = card
if let i = SelfTest.photo(frame) { try! NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent("permission.png")) } else { print("no picture of the permission steps") }
desk.end()

/// 1280 x 640, for links on GitHub, X and Discord.
final class Social: NSView {
    override var isFlipped: Bool { true }
    override func draw(_ r: NSRect) {
        fill(0, 0, 640, 320, 0x1B4ED8); words("Handful", 36, 20, 50, 0xFFFFFF, .bold)
        words("Pick your recent screenshots right on the", 36, 84, 23, 0xFFFFFF, .medium); words("message box in T3 Code. Free, for Mac.", 36, 112, 23, 0xFFFFFF, .medium)
        words("Unofficial, not made by T3", 36, 148, 14, 0xDBEAFE, .medium)
    }
}
let social = Social(frame: NSRect(x: 0, y: 0, width: 640, height: 320)), sample = strip(740, [0, 2, 3]); sample.setFrameOrigin(NSPoint(x: 36, y: 184)); social.addSubview(sample); social.clipsToBounds = true; save(social, "social.png")
try? FileManager.default.removeItem(at: tmp); exit(0)
