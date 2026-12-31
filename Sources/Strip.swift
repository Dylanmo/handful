import AppKit

protocol StripHost: AnyObject {
    var pastes: Bool { get }        // false: this app gets a copy, and the user presses ⌘V
    func paste(_ shots: [Shot])
    func copy(_ shots: [Shot])
    func dropped(_ shots: [Shot])
    func files(for shots: [Shot]) -> [URL]
    func peek(_ shot: Shot?)       // the big picture, where you can draw boxes
    var peeking: Bool { get }
    func close()
    func usedIn(_ s: Shot) -> String?
    func kept(_ s: Shot) -> Bool
    var daysText: String { get }     // how long Handful keeps its own pictures: "2 days"
    var readsFolder: Bool { get }    // false: macOS does not let Handful look in the screenshot folder
    func menu(for s: Shot) -> NSMenu
    func showKeys()
    func showSettings()
}

final class Flipped: NSView { override var isFlipped: Bool { true } }

/// A button in the top line: plain words that light up under the mouse, or T3's blue.
final class Pill: NSView {
    private let action: () -> Void, label: NSAttributedString, hot: Bool, tint: Bool
    private var over = false { didSet { needsDisplay = true } }
    override var isFlipped: Bool { true }
    init(_ s: String, hot: Bool = false, tint: Bool = false, link: Bool = false, blue: Bool = false, action: @escaping () -> Void) {
        self.action = action; self.hot = hot; self.tint = tint
        label = Look.text(s, link ? 12 : 13, hot || tint || link ? .semibold : .regular, hot ? .white : tint || blue ? Look.link : link ? Look.ink : Look.soft)
        super.init(frame: NSRect(x: 0, y: 0, width: ceil(label.size().width) + (hot || tint ? 24 : link ? 12 : 20), height: link ? 22 : 30))
        setAccessibilityElement(true); setAccessibilityRole(.button); setAccessibilityLabel(s)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { nil }
    override func accessibilityPerformPress() -> Bool { action(); return true }
    override func draw(_ r: NSRect) {
        if hot { Look.blue.setFill(); Look.round(bounds, 8).fill() } else if tint { Look.tint.setFill(); Look.round(bounds, 8).fill() } else if over { Look.hover.setFill(); Look.round(bounds, bounds.height > 24 ? 8 : 6).fill() }
        Look.centre(label, in: bounds)
    }
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func mouseEntered(with e: NSEvent) { over = true }
    override func mouseExited(with e: NSEvent) { over = false }
    override func mouseDown(with e: NSEvent) { alphaValue = 0.7 }
    override func mouseUp(with e: NSEvent) { alphaValue = 1; if bounds.contains(convert(e.locationInWindow, from: nil)) { action() } }
}

/// "Pick: [A] to [L]": keys drawn as little keycaps, with words between them.
final class KeyHint: NSView {
    enum Part { case key(String), word(String) }
    private let parts: [Part]
    override var isFlipped: Bool { true }
    init(_ p: [Part]) {
        parts = p; super.init(frame: .zero)
        setFrameSize(NSSize(width: p.reduce(0) { $0 + Self.width($1) } + CGFloat(max(0, p.count - 1)) * 5, height: 30))
    }
    required init?(coder: NSCoder) { nil }
    private static func text(_ p: Part) -> NSAttributedString { switch p { case .key(let s): return Look.text(s, 11.5, .medium, Look.soft); case .word(let s): return Look.text(s, 13, .regular, Look.soft) } }
    private static func width(_ p: Part) -> CGFloat { let w = ceil(text(p).size().width); if case .key = p { return max(19, w + 10) }; return w }
    override func draw(_ r: NSRect) {
        var x: CGFloat = 0
        for p in parts {
            let b = NSRect(x: x, y: (bounds.height - 19) / 2, width: Self.width(p), height: 19)
            if case .key = p { Look.soft.withAlphaComponent(0.6).setStroke(); Look.round(b.insetBy(dx: 0.5, dy: 0.5), 5).stroke() }
            Look.centre(Self.text(p), in: b); x += b.width + 5
        }
    }
}

final class Card: NSView, NSDraggingSource {
    static let high: CGFloat = 72, low: CGFloat = 40, side = 640, edge: CGFloat = 4.5      // edge: room for the ring
    /// The real shape at 72 px high. Never thinner than a finger, never wider than about three times the height.
    /// One you have used is finished: it steps back to 40 px.
    static func shape(_ px: NSSize?, used: Bool = false) -> NSSize {
        let high = used ? low : high; guard let p = px else { return NSSize(width: used ? 58 : 104, height: high) }
        let r = p.width / p.height, w = min(high * r, high * 2.9)
        return NSSize(width: max(used ? 20 : 34, w.rounded()), height: max(used ? 14 : 20, min(high, (w / r).rounded())))
    }
    let shot: Shot, letter: String?
    weak var strip: Strip?
    var order: Int? { didSet { needsDisplay = true; setAccessibilitySelected(order != nil) } }
    var focused = false { didSet { needsDisplay = true } }
    var boxes: [CGRect] = [] { didSet { needsDisplay = true } }
    private var image: NSImage?
    private var over = false { didSet { needsDisplay = true } }
    private let shape: NSSize, used: Bool
    private var down: NSEvent?
    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    init(_ s: Shot, strip: Strip, letter: String?, used: String?, now: Bool) {
        shot = s; self.strip = strip; self.letter = letter; self.used = used != nil; shape = Self.shape(Thumbs.pixels(s.url), used: used != nil)
        super.init(frame: NSRect(x: 0, y: 0, width: shape.width + 2 * Self.edge, height: Self.high + 2 * Self.edge))
        setAccessibilityElement(true); setAccessibilityRole(.button); setAccessibilityLabel("Screenshot \(Self.clock(s.date))"); setAccessibilityHelp(used.map { "Already used in \($0)" })
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        if let i = now ? Thumbs.load(s.url, side: Self.side) : Thumbs.ready(s.url, side: Self.side) { image = i } else { Thumbs.fetch(s.url, side: Self.side) { [weak self] in self?.image = $0; self?.needsDisplay = true } }
    }
    required init?(coder: NSCoder) { nil }
    static func clock(_ d: Date) -> String { let f = DateFormatter(); f.locale = Locale(identifier: "en_GB"); f.dateFormat = "HH:mm"; return f.string(from: d) }
    override func accessibilityPerformPress() -> Bool { strip?.toggle(shot); return true }

    var picture: NSRect { NSRect(x: Self.edge, y: Self.edge + ((Self.high - shape.height) / 2).rounded(), width: shape.width, height: shape.height) }
    /// Corner marks sit on the picture, or on the full height when the picture is very flat.
    private var corners: NSRect { used ? picture.insetBy(dx: -9, dy: -9) : shape.height >= 46 ? picture : NSRect(x: Self.edge, y: Self.edge, width: shape.width, height: Self.high) }
    /// The looking glass. A small one that is too narrow for it has it in the right-click menu.
    var eye: NSRect { let c = corners; if used { return shape.width < 44 ? .zero : NSRect(x: picture.maxX - 23, y: picture.midY - 10, width: 20, height: 20) }; return shape.width < 60 ? NSRect(x: c.maxX - 27, y: c.maxY - 27, width: 23, height: 23) : NSRect(x: c.maxX - 31, y: c.minY + 5, width: 26, height: 26) }

    override func draw(_ r: NSRect) {
        let t = picture, c = corners
        NSGraphicsContext.saveGraphicsState(); Look.round(t, 8).addClip(); Look.blank.setFill(); t.fill(); let back = used && order == nil && !focused && !over
        if let i = image {      // fills the shape; a very tall one shows its top
            let k = max(t.width / i.size.width, t.height / i.size.height), w = i.size.width * k, h = i.size.height * k
            i.draw(in: NSRect(x: t.midX - w / 2, y: t.minY, width: w, height: h), from: .zero, operation: .sourceOver, fraction: back ? 0.5 : 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue])
        }
        Look.mark.setStroke(); for b in boxes { let p = Look.round(Marks.place(b, in: t), 2); p.lineWidth = 1.5; p.stroke() }
        NSGraphicsContext.restoreGraphicsState()
        if order != nil || focused {
            (order != nil ? Look.blue : Look.focus).setStroke()
            let ring = Look.round(t.insetBy(dx: -3, dy: -3), 11); ring.lineWidth = 2; ring.stroke()
        } else { Look.line.setStroke(); Look.round(t.insetBy(dx: -0.5, dy: -0.5), 8.5).stroke() }
        if let n = order {
            let s = Look.text("\(n)", 12, .semibold, .white), b = NSRect(x: c.minX + 5, y: c.minY + 5, width: max(20, s.size().width + 10), height: 20)
            NSColor.white.setFill(); Look.round(b.insetBy(dx: -1.5, dy: -1.5), 7.5).fill(); Look.blue.setFill(); Look.round(b, 6).fill(); Look.centre(s, in: b)
        } else if used {
            let b = NSRect(x: c.minX + 5, y: c.minY + 5, width: 18, height: 18); Look.badge.setFill(); NSBezierPath(ovalIn: b).fill()
            let p = NSBezierPath(); p.move(to: NSPoint(x: b.minX + 5, y: b.minY + 9.5)); p.line(to: NSPoint(x: b.minX + 8, y: b.minY + 12.5)); p.line(to: NSPoint(x: b.minX + 13, y: b.minY + 6))
            p.lineWidth = 1.7; p.lineCapStyle = .round; p.lineJoinStyle = .round; NSColor.white.setStroke(); p.stroke()
        }
        if let l = letter, !(over && shape.width < 60) {
            let b = NSRect(x: c.minX + 5, y: c.maxY - 21, width: 16, height: 16); Look.badge.setFill(); Look.round(b, 4.5).fill(); Look.centre(Look.text(l, 10.5, .semibold, .white), in: b)
        }
        if over, eye.width > 0 {
            Look.badge.setFill(); Look.round(eye, 8).fill(); NSColor.white.setStroke()
            let m = NSRect(x: eye.midX - 6, y: eye.midY - 6, width: 9, height: 9), p = NSBezierPath(ovalIn: m); p.move(to: NSPoint(x: m.maxX - 1, y: m.maxY - 1)); p.line(to: NSPoint(x: m.maxX + 3, y: m.maxY + 3)); p.lineWidth = 1.7; p.lineCapStyle = .round; p.stroke()
        }
    }

    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
    override func mouseEntered(with e: NSEvent) { over = true }
    override func mouseExited(with e: NSEvent) { over = false }
    override func mouseDown(with e: NSEvent) { down = e }
    override func mouseDragged(with e: NSEvent) {
        guard let d = down, let s = strip, hypot(e.locationInWindow.x - d.locationInWindow.x, e.locationInWindow.y - d.locationInWindow.y) > 5 else { return }
        down = nil
        let shots = s.picked.contains(shot) ? s.picked : [shot], urls = s.host.files(for: shots), at = convert(e.locationInWindow, from: nil)
        let items = urls.enumerated().map { i, u -> NSDraggingItem in
            let it = NSDraggingItem(pasteboardWriter: u as NSURL), z = Self.shape(Thumbs.pixels(shots[i].url))
            it.setDraggingFrame(NSRect(x: at.x - z.width / 2 + CGFloat(i * 9), y: at.y - z.height / 2 + CGFloat(i * 6), width: z.width, height: z.height), contents: Thumbs.load(shots[i].url, side: Self.side))
            return it
        }
        s.dragging = shots
        beginDraggingSession(with: items, event: d, source: self)
    }
    override func mouseUp(with e: NSEvent) {
        guard down != nil else { return }; down = nil
        if eye.contains(convert(e.locationInWindow, from: nil)) { if e.clickCount == 1 { strip?.look(at: shot) } }
        else if e.clickCount == 2 { strip?.addNow(shot) }
        else if e.clickCount == 1 { strip?.click(shot, range: e.modifierFlags.contains(.shift)) }
    }
    override func menu(for e: NSEvent) -> NSMenu? { strip?.host.menu(for: shot) }
    func draggingSession(_ s: NSDraggingSession, sourceOperationMaskFor c: NSDraggingContext) -> NSDragOperation { .copy }
    func draggingSession(_ s: NSDraggingSession, endedAt p: NSPoint, operation o: NSDragOperation) {
        guard let strip else { return }
        let shots = strip.dragging; strip.dragging = []
        if o != [] { strip.host.dropped(shots) }
    }
}

/// An ordinary mouse wheel moves the row sideways too.
private final class Sideways: NSScrollView {
    override func scrollWheel(with e: NSEvent) {
        guard abs(e.scrollingDeltaY) > abs(e.scrollingDeltaX), let d = documentView else { return super.scrollWheel(with: e) }
        let step = e.scrollingDeltaY * (e.hasPreciseScrollingDeltas ? 1 : 24), most = max(0, d.frame.width - contentView.bounds.width)
        contentView.scroll(to: NSPoint(x: min(max(contentView.bounds.minX - step, 0), most), y: 0)); reflectScrolledClipView(contentView)
    }
}

final class Strip: NSView {
    static let height: CGFloat = 150
    /// The row under your left and right hand: A is the newest. By place on the keyboard, so another language does not matter.
    static let letters: [(UInt16, String)] = [(0, "A"), (1, "S"), (2, "D"), (3, "F"), (5, "G"), (4, "H"), (38, "J"), (40, "K"), (37, "L")]
    unowned let host: StripHost
    private(set) var groups: [Group] = []
    private(set) var picked: [Shot] = []
    var dragging: [Shot] = []
    var docked = false { didSet { shapeUp() } }     // grows out of the message box, or a loose card
    private(set) var boxes: [URL: [CGRect]] = [:]      // drawn in the preview, until the strip closes
    weak var preview: Preview?
    private(set) var fresh: [Shot] = [], lettered: [Shot] = []
    private var used: Set<URL> = [], looking: Shot?, shut = false      // macOS keeps the screenshot folder closed
    private var cards: [Card] = [], focus = 0, anchor: Shot?, beforeClick: [Shot] = [], walked = false
    private let blur = NSVisualEffectView(), scroll = Sideways(), row = Flipped(), head = Flipped(), fade = CAGradientLayer()
    private let loadNow: Bool
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    init(width: CGFloat, host: StripHost, loadNow: Bool = false) {
        self.host = host; self.loadNow = loadNow
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: Self.height))
        blur.material = .popover; blur.blendingMode = .behindWindow; blur.state = .active; blur.autoresizingMask = [.width, .height]; blur.frame = bounds
        if !loadNow { addSubview(blur) }
        let wash = Wash(strip: self); wash.frame = bounds; wash.autoresizingMask = [.width, .height]; addSubview(wash)
        head.frame = NSRect(x: 0, y: 0, width: width, height: 42); head.autoresizingMask = [.width]
        scroll.frame = NSRect(x: 1, y: 42, width: width - 2, height: 106); scroll.autoresizingMask = [.width]; scroll.drawsBackground = false; scroll.documentView = row
        scroll.horizontalScrollElasticity = .allowed; scroll.verticalScrollElasticity = .none; scroll.contentView.drawsBackground = false
        addSubview(head); addSubview(scroll)
        if !loadNow {   // the row melts away at both ends
            scroll.wantsLayer = true; fade.colors = [NSColor.clear, .black, .black, .clear].map(\.cgColor); fade.startPoint = .zero; fade.endPoint = CGPoint(x: 1, y: 0); scroll.layer?.mask = fade
        }
        shapeUp()
    }
    required init?(coder: NSCoder) { nil }

    private final class Wash: NSView {
        weak var strip: Strip?
        init(strip: Strip) { self.strip = strip; super.init(frame: .zero) }
        required init?(coder: NSCoder) { nil }
        override var isFlipped: Bool { true }
        override func draw(_ r: NSRect) {
            let docked = strip?.docked ?? false, b = bounds
            (strip?.loadNow ?? false ? Look.card : Look.wash).setFill(); (docked ? Look.drawer(b, 16, closed: true) : Look.round(b, 16)).fill()
            Look.line.setStroke()
            if docked { Look.drawer(NSRect(x: 0.5, y: 0.5, width: b.width - 1, height: b.height), 15.5, closed: false).stroke() } else { Look.round(b.insetBy(dx: 0.5, dy: 0.5), 15.5).stroke() }
        }
    }
    private func shapeUp() {
        let k: CGFloat = 16, docked = docked
        let m = NSImage(size: NSSize(width: 2 * k + 2, height: 2 * k + 2), flipped: true) { r in NSColor.black.setFill(); (docked ? Look.drawer(r, k, closed: true) : Look.round(r, k)).fill(); return true }
        m.capInsets = NSEdgeInsets(top: k, left: k, bottom: k, right: k); m.resizingMode = .stretch; blur.maskImage = m
        subviews.forEach { $0.needsDisplay = true }
    }
    override func layout() {
        super.layout()
        CATransaction.begin(); CATransaction.setDisableActions(true); fade.frame = scroll.bounds
        let w = max(1, scroll.bounds.width); fade.locations = [0, NSNumber(value: 10 / w), NSNumber(value: 1 - 34 / w), 1]; CATransaction.commit()
    }
    override func setFrameSize(_ s: NSSize) { let wide = s.width != frame.width; super.setFrameSize(s); if wide, !groups.isEmpty { update() } }

    var all: [Shot] { groups.flatMap(\.shots) }

    func show(_ shots: [Shot], now: Date = Date()) {
        let on = walked && all.indices.contains(focus) ? all[focus] : nil
        groups = Store.groups(shots, now: now); shut = !host.readsFolder
        picked = picked.filter { shots.contains($0) }
        used = Set(shots.filter { host.usedIn($0) != nil }.map(\.url)); lettered = Array(shots.filter { !used.contains($0.url) }.prefix(Self.letters.count)); fresh = Store.fresh(shots, now: now) { used.contains($0.url) }
        row.subviews.forEach { $0.removeFromSuperview() }; cards = []
        var x: CGFloat = 13
        for g in groups {
            var cx = x
            for s in g.shots {
                let c = Card(s, strip: self, letter: lettered.firstIndex(of: s).map { Self.letters[$0].1 }, used: host.usedIn(s), now: loadNow)
                c.setFrameOrigin(NSPoint(x: cx - Card.edge, y: 5 - Card.edge)); row.addSubview(c); cards.append(c); cx = c.frame.maxX - Card.edge + 9
            }
            let l = NSTextField(labelWithAttributedString: Look.text(g.title, 12, .regular, Look.soft)); l.sizeToFit(); l.setFrameOrigin(NSPoint(x: x - 2, y: 82)); row.addSubview(l)
            var end = l.frame.maxX
            if g.burst {
                let b = Pill("Pick all \(g.shots.count)", link: true) { [weak self] in self?.pickAll(g) }
                b.setFrameOrigin(NSPoint(x: end, y: 79)); row.addSubview(b); end = b.frame.maxX
            }
            x = max(cx - 9, end) + 18
        }
        if shots.isEmpty {
            let l = NSTextField(labelWithAttributedString: Look.text(shut ? "Handful can't read your screenshot folder." : "No screenshots yet. Take one and it shows up here.", 13, .regular, Look.soft)); l.sizeToFit(); l.setFrameOrigin(NSPoint(x: 13, y: 26)); row.addSubview(l)
            if shut { let b = Self.allow(); b.setFrameOrigin(NSPoint(x: l.frame.maxX, y: l.frame.midY - b.frame.height / 2)); row.addSubview(b) }
        }
        row.frame = NSRect(x: 0, y: 0, width: max(x + 18, scroll.bounds.width), height: 106)
        focus = on.flatMap { all.firstIndex(of: $0) } ?? 0; walked = on != nil; update()
    }

    /// What Return adds when nothing is picked: the newest, or the one you walked to. Never by itself one that you used already.
    private var ready: Shot? { all.indices.contains(focus) && (walked || !used.contains(all[focus].url)) ? all[focus] : nil }

    private static func allow() -> Pill { Pill("Allow in System Settings", link: true, blue: true) { NSWorkspace.shared.open(Access.filesSettings) } }
    private func update() {
        let ready = ready
        for (i, c) in cards.enumerated() { c.order = picked.firstIndex(of: c.shot).map { $0 + 1 }; c.focused = i == focus && ready != nil && (picked.isEmpty || walked); c.boxes = boxes[c.shot.url] ?? [] }
        head.subviews.forEach { $0.removeFromSuperview() }
        let t = NSTextField(labelWithAttributedString: Look.text("Screenshots", 13, .semibold)); t.sizeToFit(); t.setFrameOrigin(NSPoint(x: 12, y: (42 - t.frame.height) / 2)); head.addSubview(t)
        guard !cards.isEmpty else { return }
        let keys = Pill("Shortcuts") { [weak self] in self?.host.showKeys() }
        var views: [NSView], room = bounds.width - t.frame.maxX - 24
        if picked.isEmpty {
            let does = host.pastes ? "adds " : "copies "; views = []
            if !lettered.isEmpty { views.append(KeyHint([.word("Pick:"), .key("A")] + (lettered.count > 1 ? [.word("to"), .key(Self.letters[lettered.count - 1].1)] : []))) }
            views.append(KeyHint(ready == nil ? [.word("Nothing new")] : [.key("↩"), .word(does + (focus == 0 && !used.contains(all[0].url) ? "the newest" : "this one"))]))
            views.append(keys); if fresh.count > 1 { views.append(Pill("\(host.pastes ? "Add" : "Copy") \(fresh.count) new ⇧↩", tint: true) { [weak self] in self?.addNew() }) }
        } else {
            let name = "\(host.pastes ? "Add" : "Copy") \(picked.count) ↩"
            views = [keys, Pill("Clear") { [weak self] in self?.clear() }, Pill("Copy") { [weak self] in self.map { $0.host.copy($0.picked) } }, Pill(name, hot: true) { [weak self] in self.map { $0.host.paste($0.picked) } }]
            if !host.pastes { views.remove(at: 2) }     // one Copy is enough
        }
        func wide(_ v: [NSView]) -> CGFloat { v.reduce(0) { $0 + $1.frame.width + 12 } }
        // Your saved screenshots are missing here, so that is said first. The hints make room for it, the buttons for what you picked do not
        var warn: [NSView] = shut ? [KeyHint([.word("Can't read your screenshot folder.")]), Self.allow()] : [], x = t.frame.maxX + 12
        if !picked.isEmpty, wide(views) + wide(warn) > room { warn = [] }
        while views.count > (warn.isEmpty ? 1 : 0), wide(views) + wide(warn) > room { views.removeFirst() }      // a narrow chat shows less
        if wide(warn) > room { if wide(warn) + 12 <= bounds.width { t.removeFromSuperview(); x = 12 } else { warn.removeFirst() } }
        for v in warn { v.setFrameOrigin(NSPoint(x: x, y: (42 - v.frame.height) / 2)); head.addSubview(v); x = v.frame.maxX + 4 }
        room = bounds.width - 8
        for (i, v) in views.enumerated().reversed() { v.setFrameOrigin(NSPoint(x: room - v.frame.width, y: 6)); head.addSubview(v); room = v.frame.minX - (i > 0 && (v is KeyHint || views[i - 1] is KeyHint) ? 16 : 4) }
    }

    // MARK: Picking

    func click(_ s: Shot, range: Bool = false) { beforeClick = picked; toggle(s, range: range) }
    func toggle(_ s: Shot, range: Bool = false) {
        let list = all; walked = false
        if range, let a = anchor.flatMap({ list.firstIndex(of: $0) }), let b = list.firstIndex(of: s) {
            for x in list[min(a, b)...max(a, b)].reversed() where !picked.contains(x) { picked.append(x) }   // oldest first
        } else if let i = picked.firstIndex(of: s) { picked.remove(at: i) } else { picked.append(s) }
        anchor = s; focus = list.firstIndex(of: s) ?? 0; update()
    }
    /// Double-click: straight into the chat. What was already picked goes along, in its own order. The first of the two clicks does not count.
    func addNow(_ s: Shot) { host.paste(beforeClick.contains(s) ? beforeClick : beforeClick + [s]) }
    /// A row of screenshots is a story: picked in the order they were taken.
    func pickAll(_ g: Group) { for s in g.shots.reversed() where !picked.contains(s) { picked.append(s) }; walked = false; update() }
    /// Everything new in one go, in the order you took it. What you picked first goes first.
    func addNew() { let n = fresh.reversed().filter { !picked.contains($0) }; if !(picked.isEmpty && n.isEmpty) { host.paste(picked + n) } }
    /// The same picture at a new place, after Keep. It stays picked, with its boxes.
    func moved(_ a: Shot, to b: Shot) { if let m = boxes.removeValue(forKey: a.url) { boxes[b.url] = m }; picked = picked.map { $0 == a ? b : $0 }; if anchor == a { anchor = b } }
    func clear() { picked = []; boxes = [:]; walked = false; focus = 0; update(); preview?.refresh() }
    func look(at s: Shot) { focus = all.firstIndex(of: s) ?? focus; walked = true; update(); peek(s) }
    private func peek(_ s: Shot?) { looking = s; host.peek(s) }

    // MARK: Boxes

    /// A box on a picture also picks it: you do not draw on something you leave behind.
    func mark(_ s: Shot, _ b: CGRect) { boxes[s.url, default: []].append(b); if !picked.contains(s) { picked.append(s) }; update(); preview?.refresh() }
    private func unmark() { guard let s = looking, boxes[s.url]?.popLast() != nil else { return }; update(); preview?.refresh() }
    private var shown: [Shot] { guard let s = looking, !picked.contains(s) else { return picked }; return picked + [s] }
    func addShown() { host.paste(shown) }
    /// The button under the large picture. With more pictures picked they all go along, so then it counts those.
    func addsShown(_ n: Int) -> String { "\(host.pastes ? "Add" : "Copy") \(shown.count < 2 ? "with \(Marks.name(n))" : "\(shown.count)") ↩" }

    // MARK: Keys

    override func keyDown(with e: NSEvent) {
        let list = all, f = e.modifierFlags, shift = f.contains(.shift), cmd = f.contains(.command), here = list.indices.contains(focus) ? list[focus] : nil
        if cmd {
            switch e.keyCode {
            case 0: if let g = groups.first(where: { $0.burst && here.map($0.shots.contains) ?? false }) ?? groups.first(where: \.burst) ?? groups.first { pickAll(g) }
            case 13: host.close()       // Command W, for when another app takes Esc
            case 43: host.showSettings()      // Command and comma, as in every Mac app
            case 8: if !picked.isEmpty { host.copy(picked) } else if let here { host.copy([here]) }
            default: break
            }
            return
        }
        if let i = Self.letters.firstIndex(where: { $0.0 == e.keyCode }), !f.contains(.control) {
            guard lettered.indices.contains(i), !e.isARepeat else { return }; let s = lettered[i]
            if shift { beforeClick = picked; addNow(s) } else { toggle(s); if let n = list.firstIndex(of: s) { reveal(n) } }
            return
        }
        if e.isARepeat, [36, 76, 49].contains(e.keyCode) { return }     // held down a little long: still once
        switch e.keyCode {
        case 53: if host.peeking { peek(nil) } else { host.close() }
        case 36, 76:
            if shift { addNew() } else if host.peeking, let s = looking, !(boxes[s.url] ?? []).isEmpty { addShown() }
            else if !picked.isEmpty { host.paste(picked) } else if let s = ready { host.paste([s]) }
        case 49: if let here { walked = true; update(); peek(host.peeking ? nil : here) }
        case 51, 117: if host.peeking { unmark() } else { clear() }
        case 44: host.showKeys()
        case 123, 124:
            let n = focus + (e.keyCode == 124 ? (ready == nil && picked.isEmpty ? 0 : 1) : -1); guard list.indices.contains(n) else { return }
            if shift { for i in [focus, n] where !picked.contains(list[i]) { picked.append(list[i]) } }
            focus = n; walked = true; update(); reveal(n); if host.peeking { peek(list[n]) }
        case 125, 126: if let here { toggle(here); walked = true; update() }
        default: break
        }
    }
    private func reveal(_ i: Int) { cards[i].scrollToVisible(cards[i].bounds.insetBy(dx: -34, dy: 0)) }
    override func performKeyEquivalent(with e: NSEvent) -> Bool {
        if e.modifierFlags.contains(.command), [0, 8, 13, 43].contains(e.keyCode) { keyDown(with: e); return true }
        return super.performKeyEquivalent(with: e)
    }
}
