import AppKit

/// The clips in Settings, drawn by macOS itself (Core Animation): "How it works" from clips.json, the permission steps from perms.json, and the one on top of Apps from RuleClip.swift.
/// The two files come from the project folder settings/, where a page uses them too. Change a clip there, never here.
/// Every layer's own values are its last frame. An animation only says where it came from, so without movement you see the finished picture.
struct ClipBook: Decodable {
    struct Art: Decodable { let w, h: CGFloat, svg: String }
    struct Key: Decodable { let act: String?, k: [String]?, at: [Double], hold: Double?
        init(act: String? = nil, k: [String]? = nil, at: [Double], hold: Double? = nil) { self.act = act; self.k = k; self.at = at; self.hold = hold }
        enum C: CodingKey { case act, k, at, hold }
        init(from d: Decoder) throws { let c = try d.container(keyedBy: C.self); act = try c.decodeIfPresent(String.self, forKey: .act); k = try c.decodeIfPresent([String].self, forKey: .k); hold = try c.decodeIfPresent(Double.self, forKey: .hold); at = try (try? c.decode([Double].self, forKey: .at)) ?? [c.decode(Double.self, forKey: .at)] }
    }
    struct Stop: Decodable { let t, v: Double, ease: String?
        init(_ t: Double, _ v: Double, _ ease: String? = nil) { self.t = t; self.v = v; self.ease = ease }
        init(from d: Decoder) throws { var c = try d.unkeyedContainer(); t = try c.decode(Double.self); v = try c.decode(Double.self); ease = c.isAtEnd ? nil : try c.decode(String.self) }
    }
    struct Node: Decodable { var t: String, x, y, w, h: CGFloat
        // One by one: Swift 6.4 only gives each of them a default of nothing this way.
        var r: CGFloat? = nil; var bw: CGFloat? = nil; var z: CGFloat? = nil; var wt: CGFloat? = nil; var o: CGFloat? = nil; var s: CGFloat? = nil; var f: String? = nil; var b: String? = nil; var k: String? = nil; var text: String? = nil; var al: String? = nil; var top: Int? = nil; var sh: Int? = nil; var clip: Int? = nil; var c: Int? = nil; var i: Int? = nil; var n: [Node]? = nil; var a: [String: [Stop]]? = nil }
    /// One thing to do, with the moment it starts and the moment that shows it best.
    struct Step: Decodable { let t: String, s: String?, at, still: Double }
    struct Clip: Decodable { let id, title, line, say: String, dur: Double, stills: [Double], coming: Int?, keys: [Key], n: [Node]; var steps: [Step]? = nil }
    let w, h: CGFloat, colours: [String: [String]], art: [String: Art], clips: [Clip]
    static func read(_ u: URL) throws -> ClipBook { try JSONDecoder().decode(ClipBook.self, from: Data(contentsOf: u)) }
}

final class ClipView: NSView {
    let book: ClipBook, clip: ClipBook.Clip
    /// The shortcuts as they are now: ["open": "⌥S", "newest": …, "shoot": …, "choose": …]. Set it again after a change.
    var keys: [String: String] { didSet { build() } }
    /// The icons of the AI apps on this Mac, for 1, 2 and 3. Without them a neutral drawing is used.
    var icons: [Int: NSImage] = [:] { didSet { build() } }
    var done: () -> Void = {}
    /// The middle of the row of keys. Without it: low, in the centre.
    var keySpot: CGPoint? { didSet { build() } }
    private(set) var stage = CALayer()
    private var moves: [(CALayer, CAKeyframeAnimation)] = [], pictures: [String: CGImage] = [:], run = 0, still = 0
    private var dark: Bool { effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
    override var isFlipped: Bool { true }
    /// Always the size of the drawing. SwiftUI starts a view at nothing by nothing, and asking for the frame then keeps it there.
    override var intrinsicContentSize: NSSize { NSSize(width: book.w, height: book.h) }

    init(_ book: ClipBook, _ clip: ClipBook.Clip, keys: [String: String]) {
        self.book = book; self.clip = clip; self.keys = keys
        super.init(frame: NSRect(x: 0, y: 0, width: book.w, height: book.h)); wantsLayer = true; layer?.masksToBounds = true
        setAccessibilityElement(true); setAccessibilityRole(.button); build()
    }
    required init?(coder: NSCoder) { nil }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); build() }
    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); build() }
    override func accessibilityPerformPress() -> Bool { play(); return true }

    // MARK: Playing

    /// Plays once from the start. With "Reduce motion" it jumps to the next still picture instead, and ends with the finished one.
    func play() {
        run += 1; let me = run
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { still = still % (clip.stills.count + 1) + 1; still > clip.stills.count ? stop() : hold(clip.stills[still - 1]); return done() }
        stage.speed = 1; stage.timeOffset = 0; start(at: stage.convertTime(CACurrentMediaTime(), from: nil))
        DispatchQueue.main.asyncAfter(deadline: .now() + clip.dur) { [weak self] in guard let self, self.run == me else { return }; self.stop(); self.done() }
    }
    /// From one moment to another, and there it stays. For the steps of a permission.
    func play(from a: Double, to b: Double, done: @escaping () -> Void = {}) {
        run += 1; let me = run; stage.speed = 1; stage.timeOffset = 0; start(at: stage.convertTime(CACurrentMediaTime(), from: nil) - a)
        DispatchQueue.main.asyncAfter(deadline: .now() + b - a) { [weak self] in guard let self, self.run == me else { return }; b >= self.clip.dur - 0.1 ? self.stop() : self.hold(b); done() }
    }
    /// The finished picture.
    func stop() { run += 1; stage.speed = 1; stage.timeOffset = 0; for (l, _) in moves { l.removeAllAnimations() } }
    /// One moment, standing still.
    func hold(_ t: Double) { run += 1; start(at: 1e-9); stage.speed = 0; stage.timeOffset = t }
    func start(at t: CFTimeInterval) {
        stage.speed = 1; stage.timeOffset = 0
        for (l, a) in moves { let m = a.copy() as! CAKeyframeAnimation; m.beginTime = t; l.add(m, forKey: a.keyPath) }
    }

    // MARK: Drawing

    private func build() {
        run += 1; moves = []; pictures = [:]
        CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }
        stage.removeFromSuperlayer(); stage = CALayer(); stage.bounds = CGRect(origin: .zero, size: intrinsicContentSize); stage.anchorPoint = .zero; stage.position = .zero
        stage.backgroundColor = colour("stage"); clip.n.forEach { stage.addSublayer(layer($0)) }; if !clip.keys.isEmpty { stage.addSublayer(layer(keyRow())) }; layer?.addSublayer(stage)
        setAccessibilityLabel(clip.title); setAccessibilityHelp(keys.reduce(clip.say) { $0.replacingOccurrences(of: "{\($1.key)}", with: $1.value) })
    }
    private func hex(_ name: String) -> String { book.colours[name]?[dark ? 1 : 0] ?? "#ff00ff" }
    private func colour(_ name: String) -> CGColor {
        let s = hex(name).dropFirst(), v = UInt64(s, radix: 16) ?? 0, a = s.count == 8 ? CGFloat(v & 255) / 255 : 1, c = s.count == 8 ? v >> 8 : v
        return CGColor(srgbRed: CGFloat(c >> 16 & 255) / 255, green: CGFloat(c >> 8 & 255) / 255, blue: CGFloat(c & 255) / 255, alpha: a)
    }
    private static func font(_ z: CGFloat, _ wt: CGFloat) -> NSFont { .systemFont(ofSize: z, weight: wt >= 700 ? .bold : wt >= 600 ? .semibold : wt >= 500 ? .medium : .regular) }
    private var sharp: CGFloat { window?.backingScaleFactor ?? 2 }

    /// A drawing as a picture, three times as sharp as its largest place needs at 1x: it never gets bigger than that.
    private func picture(_ name: String, _ size: CGSize) -> CGImage? {
        let key = "\(name) \(Int(size.width))"; if let p = pictures[key] { return p }
        guard let a = book.art[name] else { return nil }
        let svg = book.colours.keys.reduce(a.svg) { $0.replacingOccurrences(of: "var(--\($1))", with: hex($1)) }
        guard let i = NSImage(data: Data(svg.utf8)), let c = CGContext(data: nil, width: Int(ceil(size.width * 3)), height: Int(ceil(size.height * 3)), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false); i.draw(in: NSRect(x: 0, y: 0, width: c.width, height: c.height)); NSGraphicsContext.restoreGraphicsState()
        pictures[key] = c.makeImage(); return pictures[key]
    }

    private func layer(_ n: ClipBook.Node) -> CALayer {
        let l = CALayer(), mid: CGFloat = n.c == 1 ? 0.5 : 0
        l.anchorPoint = CGPoint(x: mid, y: mid); l.bounds = CGRect(x: 0, y: 0, width: n.w, height: n.h); l.position = CGPoint(x: n.x + mid * n.w, y: n.y + mid * n.h)
        l.opacity = Float(n.o ?? 1); if let s = n.s { l.transform = CATransform3DMakeScale(s, s, 1) }
        l.cornerRadius = n.r ?? 0; if n.top == 1 { l.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner] }
        if n.t == "r", let f = n.f { l.backgroundColor = colour(f) }
        if let b = n.b { l.borderColor = colour(b); l.borderWidth = n.bw ?? 1 }
        if n.clip == 1 { l.masksToBounds = true }
        if n.sh == 1 { l.shadowColor = .black; l.shadowOpacity = 0.18; l.shadowRadius = 5; l.shadowOffset = CGSize(width: 0, height: 3); l.shadowPath = CGPath(roundedRect: l.bounds, cornerWidth: min(n.r ?? 0, n.h / 2), cornerHeight: min(n.r ?? 0, n.h / 2), transform: nil) }
        if n.t == "app", let i = n.i, let icon = icons[i] { l.contents = icon; l.contentsGravity = .resizeAspect }
        else if n.t == "v" || n.t == "app" { l.contents = picture(n.k ?? "app\(n.i ?? 1)", l.bounds.size); l.masksToBounds = true; l.minificationFilter = .trilinear }
        if n.t == "x", let s = n.text {
            let f = Self.font(n.z ?? 11, n.wt ?? 400), a = NSAttributedString(string: s, attributes: [.font: f, .foregroundColor: NSColor(cgColor: colour(n.f ?? "ink"))!]), z = a.size(), t = CATextLayer()
            t.string = a; t.contentsScale = max(sharp, 2) ; t.frame = CGRect(x: n.al == "c" ? (n.w - ceil(z.width)) / 2 : n.al == "r" ? n.w - ceil(z.width) : 0, y: (n.h - z.height) / 2, width: ceil(z.width) + 1, height: ceil(z.height)); l.addSublayer(t)
        }
        n.n?.forEach { l.addSublayer(layer($0)) }
        for (p, stops) in n.a ?? [:] {
            guard let last = stops.last, let path = ["x": "position.x", "y": "position.y", "w": "bounds.size.width", "h": "bounds.size.height", "o": "opacity", "s": "transform.scale"][p] else { continue }
            let all = stops + [ClipBook.Stop(clip.dur, last.v)], shift = p == "x" ? mid * n.w : p == "y" ? mid * n.h : 0, m = CAKeyframeAnimation(keyPath: path)
            m.values = all.map { CGFloat($0.v) + shift }; m.keyTimes = all.map { NSNumber(value: $0.t / clip.dur) }; m.timingFunctions = all.dropFirst().map { Self.ease($0.ease) }
            m.duration = clip.dur; m.fillMode = .both; m.isRemovedOnCompletion = false; moves.append((l, m))
        }
        return l
    }
    private static func ease(_ s: String?) -> CAMediaTimingFunction {
        switch s { case "io": return CAMediaTimingFunction(controlPoints: 0.5, 0, 0.2, 1); case "out": return CAMediaTimingFunction(controlPoints: 0.16, 1, 0.3, 1)
        case "spring": return CAMediaTimingFunction(controlPoints: 0.34, 1.56, 0.64, 1); default: return CAMediaTimingFunction(name: .linear) }
    }

    // MARK: The keys, as the user has set them. The same sizes as keys() in player.js.

    private static func caps(_ s: String) -> [String] { let mods = "⌃⌥⇧⌘", rest = s.filter { !mods.contains($0) }; return s.filter { mods.contains($0) }.map(String.init) + (rest.isEmpty ? [] : [rest]) }
    private func keyRow() -> ClipBook.Node {
        typealias N = ClipBook.Node; typealias S = ClipBook.Stop
        func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ f: String, line: Bool = false) -> N { N(t: "r", x: x, y: y, w: w, h: 26, r: 7, bw: line ? 1 : nil, f: f, b: line ? "line" : nil) }
        let groups = clip.keys.map { g -> [(k: String, at: Double, hold: Double, w: CGFloat)] in
            (g.act.map { Self.caps(keys[$0] ?? "?") } ?? g.k ?? []).enumerated().map { i, k in (k, g.act != nil || i >= g.at.count ? g.at[0] : g.at[i], g.hold ?? 0.36, k == "drag" ? 40 : max(26, NSAttributedString(string: k, attributes: [.font: Self.font(14, 600)]).size().width + 14)) }
        }
        let full = groups.reduce(CGFloat(-14)) { $0 + $1.reduce(-4) { $0 + $1.w + 4 } + 14 }, k = min(1, (book.w - 20) / full); var x: CGFloat = 0, all: [N] = []
        for g in groups {
            for c in g {
                let end = c.at + c.hold; func go(_ v: Double) -> [S] { [S(0, 0), S(c.at, 0), S(c.at + 0.06, v), S(end, v), S(end + 0.14, 0)] }
                func face(_ f: String) -> N { c.k == "drag" ? N(t: "v", x: 9, y: 5.5, w: 22, h: 18, k: f == "white" ? "dragOn" : "drag") : N(t: "x", x: 0, y: 0, w: c.w, h: 26, z: 14, wt: 600, f: f, text: c.k, al: "c") }
                all.append(box(x, 3, c.w, "edge"))
                all.append(N(t: "g", x: x, y: 0, w: c.w, h: 26, n: [box(0, 0, c.w, "cap", line: true), face("ink"), N(t: "g", x: 0, y: 0, w: c.w, h: 26, o: 0, n: [box(0, 0, c.w, "blue"), face("white")], a: ["o": go(1)])], a: ["y": go(2)])); x += c.w + 4
            }
            x += 10
        }
        return N(t: "g", x: (keySpot?.x ?? book.w / 2) - full * k / 2, y: (keySpot.map { $0.y - 14.5 } ?? 138) + 13 * (1 - k), w: full, h: 29, s: k, n: all)
    }
}

/// Six clips, one at a time: they take turns once when they come into view, the one under the mouse goes first, a click plays again.
final class ClipTour {
    private let clips: [ClipView]; private var next = 0, on = false
    init(_ c: [ClipView]) { clips = c }
    func begin() { guard !on, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }; on = true; next = 0; step() }
    private func step() { guard on, clips.indices.contains(next) else { on = false; return }; let c = clips[next]; next += 1; c.done = { [weak self] in self?.step() }; c.play() }
    /// Under the mouse, or clicked. The tour ends: the user has taken over.
    func only(_ c: ClipView) { on = false; for x in clips where x !== c { x.stop() }; c.done = {}; c.play() }
    func end() { on = false; clips.forEach { $0.stop() } }
}
