import AppKit
import ServiceManagement

/// Takes the keyboard without making Handful the active app, so T3 stays in front, also in full screen.
final class Panel: NSPanel {
    private let keyed: Bool
    override var canBecomeKey: Bool { keyed }
    init(size: NSSize, keyed: Bool = true) {
        self.keyed = keyed
        super.init(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .statusBar; collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        isOpaque = false; backgroundColor = .clear; hasShadow = true; hidesOnDeactivate = false; isReleasedWhenClosed = false; animationBehavior = .none
    }
}

/// White or black card with a thin line, for the preview and the short messages.
class Plate: NSView {
    let radius: CGFloat
    override var isFlipped: Bool { true }
    init(_ size: NSSize, radius: CGFloat) { self.radius = radius; super.init(frame: NSRect(origin: .zero, size: size)) }
    required init?(coder: NSCoder) { nil }
    override func draw(_ r: NSRect) { Look.card.setFill(); Look.round(bounds, radius).fill(); Look.line.setStroke(); Look.round(bounds.insetBy(dx: 0.5, dy: 0.5), radius - 0.5).stroke() }
}

final class App: NSObject, NSApplicationDelegate, NSWindowDelegate, StripHost, NSMenuDelegate {
    static let t3 = "com.t3tools.t3code", inset: CGFloat = 22      // T3's own drawers are 22 px narrower on both sides
    let store: Store, watcher: ClipboardWatcher, chat: ChatBox, board: NSPasteboard, loan: Loan, prefs: UserDefaults, cache: URL, sent: URL
    /// Everything can be swapped for a test: the clipboard, the way to T3, the folders.
    init(store: Store = Store(), prefs: UserDefaults = .standard, board: NSPasteboard = .general, chat: ChatBox = ChatBox(), cache: URL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("Handful"), sent: URL = Store.t3Pictures) {
        self.sent = sent; self.board = board; self.store = store; self.prefs = prefs; self.chat = chat; self.cache = cache; watcher = ClipboardWatcher(board: board); loan = Loan(board)
    }
    var onSay: ((String) -> Void)?      // a test listens here, then nothing is shown
    // Each on a line of its own: Swift 6.4 mixes up two closures that are declared in one go.
    var may: (String?) -> Bool = Access.may
    var inFront: () -> NSRunningApplication? = { NSWorkspace.shared.frontmostApplication }
    var running: (String) -> NSRunningApplication? = { NSRunningApplication.runningApplications(withBundleIdentifier: $0).first }
    var browser: (NSRunningApplication?) -> ChatApp? = { Browser.isOne($0?.bundleIdentifier) ? Browser.files : nil }
    /// What the files have to fit: the chat app in front, else what a website takes.
    private var fits: ChatApp? { known(target) ?? browser(target) }

    // MARK: Which app: the rule from Settings, Apps

    var choices: Choices { Choices(prefs) }
    /// Is it on this Mac, and as which app?
    var here: (ChatApp) -> String? = { $0.here() }
    /// The AI apps on this Mac that are turned on. Always in the same order, so 1, 2 and 3 stay what they are.
    func apps() -> [ChatApp] { ChatApp.all.filter { choices.isOn($0) && here($0) != nil } }
    /// The AI app this is, if you turned it on. One that is off is an app like any other: Handful copies there.
    func ai(_ a: NSRunningApplication?) -> ChatApp? { known(a).flatMap { choices.isOn($0) ? $0 : nil } }
    func opened(_ c: ChatApp) -> NSRunningApplication? { (choices.used.filter(c.bundles.contains) + c.bundles).lazy.compactMap { self.running($0) }.first }
    enum Goal { case chat(NSRunningApplication, ChatApp), closed(ChatApp), ask, stay, nowhere }
    /// Where a screenshot goes when you are in this app. In an AI app: the chat that is open there. Anywhere else what you chose, and normally that is the one you used last.
    func goal(from a: NSRunningApplication?) -> Goal {
        if let a, let c = ai(a) { return .chat(a, c) }
        if choices.web, browser(a) != nil { return .stay }
        let on = apps(), rule = on.count > 1 ? choices.rule : .last; if rule == .ask { return .ask }
        let same = rule == .same ? on.filter { $0.name == choices.home } : [], list = same.isEmpty ? choices.byUse(on) : same
        for c in list { if let a = opened(c) { return .chat(a, c) } }
        return list.count == 1 ? .closed(list[0]) : .nowhere
    }
    var panel: Panel?, strip: Strip?        // a test puts its own here, that is never on the screen
    private(set) var peekPanel: Panel?, toast: Panel?, settings: SettingsWindow?, card: StepsCard?, chooser: Chooser?
    private var item: NSStatusItem?, watched: [URL: DispatchSourceFileSystemObject] = [:], waiting: [URL: DispatchWorkItem] = [:], follow: Timer?
    private var target: NSRunningApplication?, home = NSPoint.zero, met: pid_t?

    func applicationDidFinishLaunching(_ n: Notification) {
        let i = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        i.button?.image = NSImage(systemSymbolName: "photo.stack", accessibilityDescription: "Handful")
        let m = NSMenu(); m.delegate = self; i.menu = m; item = i
        applyLook()
        watcher.onPicture = { [weak self] png in guard let self, self.choices.saves, self.store.saveClipboard(png: png) != nil else { return }; self.fresh() }
        watcher.start(); tidy(); watch(store.savedFolder) { [weak self] in self?.fresh() }; findPasted(); Thumbs.warm(store.recent())
        Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in self?.tidy() }
        Slot.all.forEach(start)
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            if let a = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication, let b = a.bundleIdentifier, self?.ai(a) != nil { self?.choices.remember(b); self?.chat.wake(a.processIdentifier, b) }
        }
        for c in apps() { if let a = opened(c), let b = a.bundleIdentifier { chat.wake(a.processIdentifier, b) } }
        if prefs.bool(forKey: "steps") { prefs.removeObject(forKey: "steps"); showSettings(.permissions, nil) }
        if !prefs.bool(forKey: "guided") { prefs.set(true, forKey: "guided"); showSettings(.apps) }     // once by itself, with the AI apps on this Mac turned on already
        if !prefs.bool(forKey: "started"), Bundle.main.bundlePath.contains("/Applications/") {     // first start from Applications, not from the download: start with the Mac, so no screenshot is missed
            prefs.set(true, forKey: "started"); try? SMAppService.mainApp.register()
        }
        if CommandLine.arguments.contains("--show") { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.open() } }
        if let i = CommandLine.arguments.firstIndex(of: "--settings") { let p = CommandLine.arguments.dropFirst(i + 1).first.flatMap(Part.init(rawValue:)); DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.showSettings(p) } }
    }

    /// The permission for screenshots ends with "Quit & Reopen". Then you come back where you were, and see that it is allowed.
    func applicationWillTerminate(_ n: Notification) { chat.stop(); chat.giveBack(); loan.end(); if card != nil { prefs.set(true, forKey: "steps") } }

    // MARK: Shortcuts

    var hot = HotKeys()
    /// The key of an AI app that is turned off is kept, but does nothing: other apps can use it meanwhile.
    func live(_ s: Slot) -> Bool { if case .app(let n) = s { return choices.isOn(ChatApp.all[n]) }; return true }
    /// Nothing set for this one? Then there is nothing that can go wrong.
    @discardableResult
    private func bind(_ s: Slot) -> Bool {
        guard live(s), let c = s.combo(prefs) else { hot.drop(s.id); return true }
        return hot.set(s.id, c) { [weak self] in
            switch s { case .main(.open): self?.toggle(); case .main(.newest): self?.addNewest(); case .main(.shoot): self?.shoot(); case .main(.choose): self?.shoot(choose: true); case .app(let n): self?.shoot(straight: ChatApp.all[n]) }
        }
    }
    /// Tries the new keys. If macOS refuses them, the old ones come back.
    func change(_ s: Slot, _ c: Combo?) -> Bool {
        let old = s.combo(prefs); s.save(c, prefs); if bind(s) { return true }
        s.save(old, prefs); bind(s); return false
    }
    /// More than one at once. First all of them off, because one may get the keys another one has now. When one can't be had, nothing changes. Gives back the keys that were refused.
    func change(_ all: [(Slot, Combo?)]) -> [Combo] {
        let old = all.map { ($0.0, $0.0.combo(prefs)) }; func put(_ l: [(Slot, Combo?)]) -> [Combo] { for (s, _) in l { hot.drop(s.id) }; for (s, c) in l { s.save(c, prefs) }; return l.compactMap { bind($0.0) ? nil : $0.0.combo(prefs) } }
        let bad = put(all); if !bad.isEmpty { _ = put(old) }; return bad
    }
    private func start(_ s: Slot) { if !bind(s) { say("Another app uses \(s.combo(prefs)?.label ?? ""). Choose other keys in Settings, Shortcuts.", stay: true) } }
    func turn(_ c: ChatApp, on: Bool) { choices.turn(c, on: on); if let n = ChatApp.all.firstIndex(of: c) { start(.app(n)) } }
    /// While you press new keys in Settings, the old ones do nothing.
    func pause(_ off: Bool) { for s in Slot.all { if off { hot.drop(s.id) } else { bind(s) } } }

    // MARK: Settings

    /// False in a test: then no window comes on the screen.
    var shows = true
    lazy var model = SettingsModel(self)
    func showSettings() { showSettings(nil) }
    /// Without a part it opens where you were last.
    func showSettings(_ part: Part?, _ app: ChatApp? = nil) {
        close(); hush(); card?.close(); card = nil
        if let part { model.part = part }; if let app { model.thing = app.name }
        if settings == nil { settings = SettingsWindow(model) }
        if shows { settings?.show() }
    }
    func showKeys() { showSettings(.shortcuts) }
    /// You went on: the card goes without opening Settings again, and a row that is still open goes too. Before `hush`, so its message is not in your way.
    private func clear() { card?.drop(); card = nil; chooser?.cancel(); hush() }
    /// The steps of one permission, in a small card next to System Settings. The window comes back when you are done.
    func showCard() { settings?.orderOut(nil); card?.close(); card = StepsCard(model) { [weak self] in self?.card = nil; self?.showSettings(.permissions) }; if shows { card?.show() } }

    // MARK: Menu bar

    func menuNeedsUpdate(_ m: NSMenu) {
        m.removeAllItems()
        func add(_ t: String, _ a: Selector) { m.addItem(withTitle: t, action: a, keyEquivalent: "").target = self }
        // The same names as in Settings and the README. ⌥⇧S does something else in an AI app than from another app, so its name says which. ⌥X says where it goes
        let front = inFront(), to: String; switch goal(from: front) { case .chat(_, let c), .closed(let c): to = c.full; default: to = "Chat" }
        add("Show Screenshots   \(Shortcut.open.combo(prefs).label)", #selector(openFromMenu)); add("\(ai(front) != nil ? "Add Newest Screenshot" : "Add New Screenshots")   \(Shortcut.newest.combo(prefs).label)", #selector(newestFromMenu)); add("Take Screenshot, Add to \(to)   \(Shortcut.shoot.combo(prefs).label)", #selector(shootFromMenu)); add("Take Screenshot, Choose Chat   \(Shortcut.choose.combo(prefs).label)", #selector(chooseFromMenu)); m.addItem(.separator())
        add("Settings…", #selector(settingsFromMenu)); m.items.last?.keyEquivalent = ","; m.addItem(.separator())
        m.addItem(withTitle: "Quit Handful", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
    }
    @objc private func openFromMenu() { DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { self.open() } }
    @objc private func newestFromMenu() { DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { self.addNewest() } }
    @objc private func shootFromMenu() { DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { self.shoot() } }
    @objc private func chooseFromMenu() { DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { self.shoot(choose: true) } }
    @objc private func settingsFromMenu() { DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { self.showSettings() } }
    func setLook(_ n: Int) { prefs.set(n, forKey: "look"); applyLook() }
    private func applyLook() { NSApp.appearance = [nil, NSAppearance(named: .aqua), NSAppearance(named: .darkAqua)][min(2, max(0, prefs.integer(forKey: "look")))] }

    func tidy(now: Date = Date()) { store.tidy(now: now); Store.tidyCopies(cache, now: now, except: lying.count == board.changeCount ? lying.urls : []) }
    /// What Handful itself put on the clipboard last. As long as that is still there you can press ⌘V, so the clean-up leaves those files.
    private var lying: (count: Int, urls: [URL]) = (-1, [])
    private func lies(_ urls: [URL]) { lying = (board.changeCount, urls) }

    // MARK: New screenshots

    /// Saved screenshots show up at once too. The folder is only read.
    private func watch(_ u: URL, _ then: @escaping () -> Void) {
        guard watched[u] == nil else { return }
        let fd = Darwin.open(u.path, O_EVTONLY); guard fd >= 0 else { return }
        let s = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: .write, queue: .main)
        s.setEventHandler { [weak self] in
            self?.waiting[u]?.cancel(); let w = DispatchWorkItem(block: then); self?.waiting[u] = w; DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: w)
        }
        s.setCancelHandler { Darwin.close(fd) }; s.resume(); watched[u] = s
    }
    /// What you paste in T3 with ⌘V yourself counts as used too.
    func findPasted(done: @escaping () -> Void = {}) {
        guard choices.isOn(.t3) else { return done() }       // turned off: not even a look in its folder
        watch(sent) { [weak self] in self?.findPasted() }
        let left = store.recent().filter { store.usedIn($0) == nil }, sent = sent
        looking.async { [cache] in let hit = Store.pasted(left, in: sent, copies: cache); DispatchQueue.main.async { if !hit.isEmpty { self.store.markUsed(hit, app: "T3"); self.fresh(); self.hush() }; done() } }
    }
    private let looking = DispatchQueue(label: "handful.pasted", qos: .utility)
    private func fresh() { let r = store.recent(); Thumbs.warm(r); if let s = strip, s.dragging.isEmpty { s.show(r) } }

    // MARK: Strip

    /// Can be swapped for a test, just like the rest.
    var known: (NSRunningApplication?) -> ChatApp? = { ChatApp.of($0?.bundleIdentifier) }
    var targetName: String { known(target)?.name ?? target?.localizedName ?? "this app" }
    private var inT3: Bool { ai(target) == .t3 }
    /// Only in a chat app that Handful knows. Anywhere else a paste can land in nothing, with the clipboard taken back after it. On an older macOS the OK is for every app, so that alone says nothing.
    var pastes: Bool { ai(target) != nil && allowed(target?.bundleIdentifier) }
    private func allowed(_ b: String?) -> Bool { let yes = may(b); if yes, let b { choices.had(b) }; return yes }
    /// Said once, behind "Copied": macOS can take a permission back, and "Allow Until Tomorrow" does that by itself.
    private func gone(_ c: ChatApp?, _ b: String?) -> String { guard let c, let b, choices.tellGone(b) else { return "" }; return Self.gone(c.full) }
    static func gone(_ n: String) -> String { " Handful may no longer add to \(n). See Settings, Permissions." }
    func toggle() { panel == nil ? open() : close() }

    func open() {
        guard panel == nil else { return }
        clear()
        watcher.check(now: true); findPasted(); watch(store.savedFolder) { [weak self] in self?.fresh() }; target = inFront()
        let win = Self.window(of: target) ?? NSScreen.main?.visibleFrame ?? .zero, id = target?.bundleIdentifier ?? "", docks = self.ai(target)?.box != nil && may(id), known = docks ? remembered(win) : nil
        let size = NSSize(width: known.map { $0.width - 2 * Self.inset } ?? max(420, min(692, win.width - 32)), height: Strip.height)
        let s = Strip(width: size.width, host: self); s.docked = known != nil; s.show(store.recent())
        let p = Panel(size: size), clip = NSView(frame: NSRect(origin: .zero, size: size)); clip.wantsLayer = true; clip.layer?.masksToBounds = true; clip.addSubview(s); s.autoresizingMask = [.width, .height]
        p.contentView = clip; p.isMovableByWindowBackground = known == nil; p.hasShadow = known == nil; p.delegate = self
        panel = p; strip = s
        if let b = known { p.setFrame(Self.dock(b), display: false) } else { placeLoose(win) }
        appear(s, docked: known != nil)
        p.makeKeyAndOrderFront(nil); p.makeFirstResponder(s)
        if !inT3, let a = target, let b = a.bundleIdentifier, self.ai(a) != nil { chat.wake(a.processIdentifier, b, soon: true) }
        guard docks, let pid = target?.processIdentifier else { return }
        // The first time T3 needs about two seconds to share its layout. After that a second without a message box means there is none.
        chat.find(pid, id, seconds: met == pid ? 1 : 4) { [weak self] spot in
            guard let self, self.panel === p else { return }
            if let spot { self.met = pid; self.settle(spot.box, win, slide: known == nil); self.keepUp(win) } else if known != nil { s.docked = false; p.hasShadow = true; p.isMovableByWindowBackground = true; self.placeLoose(win) }
        }
    }
    static func dock(_ box: NSRect) -> NSRect { NSRect(x: box.minX + inset, y: box.maxY - 1, width: max(280, box.width - 2 * inset), height: Strip.height) }
    private func settle(_ box: NSRect, _ win: NSRect, slide: Bool) {
        guard let p = panel, let s = strip else { return }
        let f = Self.dock(box); remember(box, win)
        if !s.docked { s.docked = true; p.hasShadow = false; p.isMovableByWindowBackground = false }
        if p.frame != f { p.setFrame(f, display: true); s.frame = NSRect(origin: .zero, size: f.size) }
        if slide { appear(s, docked: true) }
        if let q = peekPanel, let scr = p.screen?.visibleFrame { q.setFrameOrigin(Self.beside(f, q.frame.size, in: scr)) }
    }
    /// The message box grows and moves with T3's panels. Reading its place again costs next to nothing.
    private func keepUp(_ win: NSRect) {
        follow?.invalidate(); let p = panel
        follow = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in self?.chat.again { b in if let self, let b, self.panel === p, p != nil { self.settle(b.box, win, slide: false) } } }
    }
    private func appear(_ s: Strip, docked: Bool) {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        s.setFrameOrigin(NSPoint(x: 0, y: docked ? -Strip.height : -10)); s.alphaValue = docked ? 1 : 0
        NSAnimationContext.runAnimationGroup { c in c.duration = 0.18; c.timingFunction = CAMediaTimingFunction(name: .easeOut); s.animator().setFrameOrigin(.zero); s.animator().alphaValue = 1 }
    }
    /// The last place of the message box for a window of this size, so the strip is right from the first moment.
    private func key(_ w: NSRect) -> String { (inT3 ? "" : "\(target?.bundleIdentifier ?? "") ") + "\(Int(w.width))x\(Int(w.height))" }
    private func remember(_ b: NSRect, _ w: NSRect) { var d = prefs.dictionary(forKey: "box") as? [String: [Double]] ?? [:]; let v = [b.minX - w.minX, b.minY - w.minY, b.width, b.height].map(Double.init); if d[key(w)] != v { d[key(w)] = v; prefs.set(d, forKey: "box") } }
    private func remembered(_ w: NSRect) -> NSRect? { (prefs.dictionary(forKey: "box") as? [String: [Double]])?[key(w)].flatMap { $0.count == 4 ? NSRect(x: w.minX + $0[0], y: w.minY + $0[1], width: $0[2], height: $0[3]) : nil } }

    /// In other apps: a loose card, bottom middle. Drag it and it remembers, per app.
    private func placeLoose(_ win: NSRect) {
        guard let p = panel, let s = strip else { return }
        let size = NSSize(width: max(420, min(692, win.width - 32)), height: Strip.height); p.setContentSize(size); s.frame = NSRect(origin: .zero, size: size)
        home = Self.place(size, over: win)
        let off = (prefs.dictionary(forKey: "place") as? [String: [Double]])?[target?.bundleIdentifier ?? ""] ?? [0, 0]
        let screen = (NSScreen.screens.first { $0.frame.contains(NSPoint(x: win.midX, y: win.midY)) } ?? NSScreen.main)?.frame ?? win
        p.setFrameOrigin(Self.keep(NSPoint(x: home.x + off[0], y: home.y + off[1]), size: size, in: screen))
    }
    static func place(_ size: NSSize, over win: NSRect) -> NSPoint { NSPoint(x: win.midX - size.width / 2, y: win.minY + 170) }
    static func keep(_ p: NSPoint, size: NSSize, in s: NSRect) -> NSPoint { NSPoint(x: min(max(p.x, s.minX + 8), s.maxX - size.width - 8), y: min(max(p.y, s.minY + 8), s.maxY - size.height - 8)) }

    static func window(of app: NSRunningApplication?) -> NSRect? {
        guard let pid = app?.processIdentifier, let top = NSScreen.screens.first?.frame.maxY,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return nil }
        return front(list, pid).map { NSRect(x: $0.minX, y: top - $0.maxY, width: $0.width, height: $0.height) }
    }
    /// macOS lists windows from front to back. The front one is the one you work in, not the biggest one.
    static func front(_ list: [[String: Any]], _ pid: pid_t) -> CGRect? {
        list.lazy.filter { $0[kCGWindowOwnerPID as String] as? pid_t == pid && $0[kCGWindowLayer as String] as? Int == 0 }
            .compactMap { ($0[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) } }.first { $0.width > 300 && $0.height > 200 }
    }

    func close() {
        guard let p = panel else { return }
        let loose = !(strip?.docked ?? true)
        panel = nil; strip = nil; follow?.invalidate(); follow = nil; peek(nil); chat.stop()
        if loose, !inT3, let b = target?.bundleIdentifier { var d = prefs.dictionary(forKey: "place") as? [String: [Double]] ?? [:]; d[b] = [p.frame.minX - home.x, p.frame.minY - home.y]; prefs.set(d, forKey: "place") }
        p.delegate = nil; p.orderOut(nil)
    }
    func windowDidResignKey(_ n: Notification) {
        guard strip?.dragging.isEmpty ?? true else { return }
        chat.trace("the strip lost the keyboard, \(NSApp.keyWindow.map { "\(type(of: $0))" } ?? "no window of Handful") has it, in front \(inFront()?.bundleIdentifier ?? "nothing"), big picture \(peeking)"); close()
    }

    // MARK: What the strip asks for

    /// For dragging: one file for each picture, never parts, because the drag shows one card for each.
    func files(for shots: [Shot]) -> [URL] { var a = fits; a?.cuts = false; return Self.files(shots, strip?.boxes ?? [:], for: a, cache: cache) }
    /// A picture with boxes goes as a copy with the boxes in it. For a chat they also fit the limits of that app.
    static func files(_ shots: [Shot], _ boxes: [URL: [CGRect]], for app: ChatApp?, cache: URL) -> [URL] {
        let s = shots.filter { FileManager.default.fileExists(atPath: $0.url.path) }.map { s in boxes[s.url].flatMap { Marks.copy(s, $0, to: cache) } ?? s }
        return app.map { Store.fitted(s, for: $0, cache: cache) } ?? s.map(\.url)
    }
    /// Thrown away while the strip was open.
    static func lost(_ n: Int) -> String { n == 1 ? "That screenshot was moved or deleted." : "Those screenshots were moved or deleted." }
    static func copied(_ n: Int, of all: Int) -> String { n < all ? "\(n) of \(all) copied. Press ⌘V to paste." : n == 1 ? "Copied. Press ⌘V to paste." : "\(n) copied. Press ⌘V to paste them.\(n > all ? " A long picture is in parts." : "")" }
    func usedIn(_ s: Shot) -> String? { store.usedIn(s) }

    var readsFolder: Bool { !store.blocked }
    func kept(_ s: Shot) -> Bool { store.isKept(s) }
    var daysText: String { choices.daysText }

    func copy(_ shots: [Shot]) { copy(shots, "") }
    /// `instead` is what it says when copying was not the plan: what happened, and what to do now.
    private func copy(_ shots: [Shot], _ instead: String, more: String = "", boxes: [URL: [CGRect]]? = nil) {
        let boxes = boxes ?? strip?.boxes ?? [:], app = fits, cache = cache
        close()     // first, because a big picture with boxes needs a moment
        work.async {
            let urls = Self.files(shots, boxes, for: app, cache: cache)
            DispatchQueue.main.async {
                guard !urls.isEmpty else { return self.say(Self.lost(shots.count)) }      // your clipboard stays as it is
                self.watcher.check(now: true); Paster.write(urls, to: self.board); self.lies(urls); self.loan.leave(); self.watcher.ignoreCurrent()
                self.say(instead.isEmpty ? Self.copied(urls.count, of: shots.count) + (app?.note(urls.count) ?? "") + more : instead, stay: !(instead + more).isEmpty)
            }
        }
    }
    /// macOS saves a screenshot only when its small floating picture goes. Until then the newest file is the one before it. Swapped in a test.
    var floats: () -> Bool = { NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.screencaptureui").contains { App.shown(CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? [], $0.processIdentifier) } }
    /// Its tool runs only around a screenshot. So anything of it that you can see counts, on any layer: only owners and sizes are read.
    static func shown(_ list: [[String: Any]], _ pid: pid_t) -> Bool {
        list.contains { $0[kCGWindowOwnerPID as String] as? pid_t == pid && $0[kCGWindowAlpha as String] as? Double ?? 1 > 0 && ($0[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) }.map { $0.width > 20 && $0.height > 20 } ?? false }
    }
    /// The newest one goes straight into the chat, without the strip. From another app the AI app comes to the front, and everything new goes along: you took those there, for the chat.
    func addNewest() {
        let boxes = strip?.boxes ?? [:]     // before the strip closes: what you drew goes along
        clear(); watcher.check(now: true)
        let all = store.recent(), list = all.filter(Store.sure), copied = all.first.map { $0.fromClipboard && Date().timeIntervalSince($0.date) < 10 && store.usedIn($0) == nil } ?? false
        if !copied, floats() { return say("Your new screenshot is not saved yet. When the small picture in the corner is gone, press \(Shortcut.newest.combo(prefs).label) again.", stay: true) }     // your list stays open, with what you drew
        close(); target = inFront()
        func shut() -> Bool { guard store.blocked else { return false }; say("Handful can't read your screenshot folder. Allow it in System Settings, Files & Folders.", stay: true); return true }
        guard !all.isEmpty else { if !shut() { say("No screenshots yet") }; return }
        // Never one that you used already: that is not new, and you would not see that it went in again
        let inside = ai(target) != nil, newest = list.prefix(1).filter { store.usedIn($0) == nil || boxes[$0.url] != nil }, new = inside ? [] : Array(Store.fresh(list) { store.usedIn($0) != nil }.reversed()), shots = new.isEmpty ? newest : new
        guard !shots.isEmpty else {
            let other = all.first.map { !Store.sure($0) && store.usedIn($0) == nil } ?? false     // there, but macOS did not mark it as a screenshot
            if !shut() { say("No new screenshots. Press \(Shortcut.open.combo(prefs).label) to pick \(other ? "the newest picture" : "an older one").") }; return }
        if inside { paste(shots, boxes: boxes) } else { bring(shots, boxes: boxes) }
    }

    // MARK: One key: take a screenshot, straight into the chat

    var mayShoot: () -> Bool = Access.mayShoot
    /// Asks macOS once. A second try without the OK opens the right page.
    var askShoot: (Bool) -> Void = { again in if again { NSWorkspace.shared.open(Access.screenSettings) } else { CGRequestScreenCaptureAccess() } }
    /// The Mac's own screenshot tool: drag an area, or press Space for a whole window. No file means the user stopped it.
    var capture: (URL, @escaping () -> Void) -> Void = { to, done in
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture"); p.arguments = ["-i", to.path]
        p.terminationHandler = { _ in DispatchQueue.main.async(execute: done) }; if (try? p.run()) == nil { done() }
    }
    private var shooting = false
    /// With `choose` it does not go into the chat that is open: you choose the app, and there another chat or a new one. With `straight` it always goes to that app.
    func shoot(choose: Bool = false, straight: ChatApp? = nil) {
        guard !shooting else { return }
        close(); clear(); watcher.check(now: true); target = inFront()
        guard mayShoot() else {
            let again = prefs.bool(forKey: "askedShoot"); prefs.set(true, forKey: "askedShoot"); askShoot(again)
            return say("\(again ? "Turn on Handful in this list" : "macOS now asks about screen recording. Turn on Handful"), then press \((straight.flatMap(ChatApp.all.firstIndex(of:)).flatMap { Slot.app($0).combo(prefs) } ?? (choose ? Shortcut.choose : .shoot).combo(prefs)).label) again.", stay: true)
        }
        let to = FileManager.default.temporaryDirectory.appendingPathComponent("handful-\(UUID().uuidString).png"); shooting = true
        capture(to) { [weak self] in
            guard let self else { return }; self.shooting = false; defer { try? FileManager.default.removeItem(at: to) }
            guard let png = try? Data(contentsOf: to), !png.isEmpty else { return }
            guard let u = self.store.saveClipboard(png: png), let s = self.store.recent().first(where: { $0.url.lastPathComponent == u.lastPathComponent }) else { return self.say("Couldn't save the screenshot. Try again.", stay: true) }
            self.fresh()
            if let c = straight { self.bring([s], self.opened(c).map { .chat($0, c) } ?? .closed(c)) }
            else if choose { self.pick([s], taken: true) { self.offer(s, to: $0) } }
            else { self.bring([s], taken: true) }
        }
    }
    /// One of your AI apps, or the page you are on in the browser.
    enum Pick: Equatable { case app(ChatApp), browser }
    /// The row with 1, 2, 3. With one app there is nothing to choose, so it goes straight on.
    private func pick(_ shots: [Shot], taken: Bool, then: @escaping (Pick?) -> Void) {
        let on = apps(), list = on.map(Pick.app) + (choices.web && ai(target) == nil && browser(target) != nil ? [.browser] : [])
        guard list.count > 1 else { return then(list.first) }
        chooser?.cancel()       // a second row would close the first one, and take itself away with it
        let last = choices.byUse(on).first.flatMap(on.firstIndex(of:)) ?? 0
        chooser = Chooser(list, last: last, picture: shots.last?.url, count: shots.count) { [weak self] p in
            guard let self else { return }; self.chooser = nil
            if let p { return then(p) }
            if taken { self.say("Not added. Press \(Shortcut.open.combo(self.prefs).label) to find it with your screenshots.") }     // you took it, so it is not thrown away
        }
        if shows { chooser?.show(over: Self.window(of: target) ?? NSScreen.main?.visibleFrame ?? .zero) }
    }
    /// On the clipboard to stay, because you paste it yourself once you are in the right chat. That paste is what marks it as used.
    private func offer(_ s: Shot, to p: Pick?) {
        guard case .app(let c)? = p else { return copy([s]) }
        ready([s], for: c) { _ in
            let a = self.opened(c), b = a?.bundleIdentifier ?? self.here(c)
            if b != "com.openai.chat", let l = c.fresh.flatMap(URL.init(string:)), self.link(l) { return self.say("Copied. Press ⌘V in the new \(c.full) chat.", stay: true) }
            guard let a else { return self.start(c) }
            self.chat.raise(a) { ok in
                guard ok else { return self.say(Self.away(c.full), stay: true) }
                guard c == .t3 else { return self.say("Copied. Go to a chat, then press ⌘V.", stay: true) }
                self.chat.search(a.processIdentifier) { self.say($0 ? "Copied. Choose a chat, then press ⌘V." : "Copied. Go to a chat, then press ⌘V.", stay: true) }
            }
        }
    }
    /// You chose an app that is not open. The pictures are on the clipboard already.
    private func start(_ c: ChatApp) { if let b = here(c) { launch(b) }; say(Self.opens(c.full), stay: true) }
    var launch: (String) -> Void = { b in if let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: b) { NSWorkspace.shared.openApplication(at: u, configuration: NSWorkspace.OpenConfiguration()) } }
    /// On the clipboard to stay, in a size this app takes.
    private func ready(_ shots: [Shot], for app: ChatApp, boxes: [URL: [CGRect]] = [:], then: @escaping (Int) -> Void) {
        let cache = cache
        work.async {
            let urls = Self.files(shots, boxes, for: app, cache: cache)
            DispatchQueue.main.async {
                guard !urls.isEmpty else { return self.say(Self.lost(shots.count)) }
                self.watcher.check(now: true); Paster.write(urls, to: self.board); self.lies(urls); self.loan.leave(); self.watcher.ignoreCurrent(); then(urls.count)
            }
        }
    }

    // Each time the pictures are on the clipboard already, so ⌘V is all that is left to do.
    static func closed(_ n: String) -> String { "\(n) is not open. Open it, then press ⌘V." }
    static func opens(_ n: String) -> String { "Copied. \(n) opens now. Go to a chat, then press ⌘V." }
    static let noneOpen = "No AI app is open. Open one, then press ⌘V."
    static func away(_ n: String) -> String { "Couldn't switch to \(n). Go there and press ⌘V." }
    static func left(_ n: String) -> String { "\(n) didn't stay in front. Go there and press ⌘V." }
    static func refused(_ n: String) -> String { "Couldn't paste into \(n). Click in the message box, then press ⌘V." }
    static let noBox = "No message box found. Open a chat, then press ⌘V.", noCursor = "Not added yet. Click in the message box, then press ⌘V.", changed = "Not added: the clipboard changed. Try again."
    var link: (URL) -> Bool = { NSWorkspace.shared.open($0) }
    /// To where the rule says, wherever you are now.
    private func bring(_ shots: [Shot], _ g: Goal? = nil, taken: Bool = false, boxes: [URL: [CGRect]] = [:]) {
        switch g ?? goal(from: target) {
        case .chat(let a, let c): put(shots, a, c, boxes)
        case .closed(let c): ready(shots, for: c, boxes: boxes) { _ in self.say(Self.closed(c.full), stay: true) }
        case .stay: copy(shots, "", boxes: boxes)
        case .nowhere: copy(shots, apps().isEmpty ? "" : Self.noneOpen, boxes: boxes)
        case .ask: pick(shots, taken: taken) { p in
            guard case .app(let c)? = p else { return self.copy(shots, "", boxes: boxes) }
            if let a = self.opened(c) { self.put(shots, a, c, boxes) } else { self.ready(shots, for: c, boxes: boxes) { _ in self.start(c) } }
        }
        }
    }
    /// Into the chat that is open in this app. Without permission for it the app still comes to the front, and you press ⌘V.
    private func put(_ shots: [Shot], _ a: NSRunningApplication, _ c: ChatApp, _ boxes: [URL: [CGRect]]) {
        let b = a.bundleIdentifier ?? c.bundles[0], far = target?.processIdentifier != a.processIdentifier && apps().count > 1
        guard allowed(b) else {
            return ready(shots, for: c, boxes: boxes) { n in
                self.chat.raise(a) { ok in if ok { self.store.markUsed(shots, app: c.name) }; let gone = ok ? self.gone(c, b) : ""; self.say(ok ? Self.copied(n, of: shots.count) + c.note(n) + gone : Self.away(c.full), stay: !ok || !gone.isEmpty) }
            }
        }
        chat.raise(a) { [weak self] ok in
            guard let self else { return }; guard ok else { return self.copy(shots, Self.away(c.full), boxes: boxes) }
            self.target = a; self.send(shots, to: a.processIdentifier, c.name, chatty: c == .t3, seconds: 4, back: a, tell: far, boxes: boxes)
        }
    }
    func paste(_ shots: [Shot]) { paste(shots, boxes: nil) }
    private func paste(_ shots: [Shot], boxes: [URL: [CGRect]]?) {
        guard pastes else {
            store.markUsed(shots, app: targetName); return copy(shots, "", more: gone(ai(target), target?.bundleIdentifier), boxes: boxes)
        }
        send(shots, to: target?.processIdentifier, targetName, chatty: inT3, boxes: boxes)
    }
    func send(_ shots: [Shot], to pid: pid_t?, _ name: String, chatty: Bool, seconds: Double = 1.5, back: NSRunningApplication? = nil, tell: Bool = false, boxes: [URL: [CGRect]]? = nil) {
        let cache = cache, boxes = boxes ?? strip?.boxes ?? [:], app: ChatApp? = chatty ? .t3 : known(target), bundle = target?.bundleIdentifier
        close()     // first, because a picture over 10 MB needs half a second to get smaller
        work.async {
            let urls = Self.files(shots, boxes, for: app ?? self.browser(self.target), cache: cache)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { self.lend(urls, to: pid, name, shots, app, bundle, seconds, back, tell) }
        }
    }
    private let work = DispatchQueue(label: "handful.files", qos: .userInitiated)      // one after the other, so two in a row stay in order
    private func lend(_ urls: [URL], to pid: pid_t?, _ name: String, _ shots: [Shot], _ app: ChatApp?, _ bundle: String?, _ seconds: Double, _ back: NSRunningApplication?, _ tell: Bool) {
        guard !urls.isEmpty else { return say(Self.lost(shots.count)) }
        watcher.check(now: true); let turn = loan.take(urls); lies(urls); watcher.ignoreCurrent()
        func yours(_ why: String) { guard loan.has(turn) else { return say(Self.changed, stay: true) }; loan.leave(turn); say(why, stay: true) }     // "press ⌘V" only while our pictures are still on it
        var back = back; let full = app?.full ?? name
        func press() {
            // Another app took the front back? Once more, but only when it was Handful that brought T3 there
            if let t = back, loan.has(turn), inFront()?.processIdentifier != pid { back = nil; chat.trace("\(name) lost the front, once more"); return chat.raise(t) { $0 ? into() : yours(Self.left(full)) } }
            guard loan.has(turn) else { chat.trace("not pasted: the clipboard is not ours any more"); return yours("") }
            guard let pid, inFront()?.processIdentifier == pid else { chat.trace("not pasted: in front \(inFront()?.bundleIdentifier ?? "nothing")"); return yours(Self.left(full)) }
            chat.paste(into: pid) { ok in
                guard ok else { self.chat.trace("not pasted: the Paste of \(name) did not answer"); return yours(Self.refused(full)) }
                self.store.markUsed(shots, app: name)
                // With two or more AI apps, and you were somewhere else: which one was it?
                let said = (tell ? "Added to \(full)." : "") + (app?.note(urls.count) ?? ""); if !said.isEmpty { self.say(said.trimmingCharacters(in: .whitespaces)) }
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { if self.loan.giveBack(turn) { self.watcher.ignoreCurrent() } }
            }
        }
        func into() {
            guard let app, let pid else { return press() }
            if app == .t3 { chat.focus(pid, seconds: seconds) { $0 ? press() : yours(Self.noBox) } }
            else { chat.typing(pid, bundle ?? "") { $0 ? press() : yours(Self.noCursor) } }      // never into nothing: the pictures stay on the clipboard
        }
        into()
    }
    func dropped(_ shots: [Shot]) { store.markUsed(shots, app: targetName); close() }

    func menu(for s: Shot) -> NSMenu {
        let m = NSMenu()
        func add(_ t: String, _ a: Selector) { let i = m.addItem(withTitle: t, action: a, keyEquivalent: ""); i.target = self; i.representedObject = s.url }
        if s.fromClipboard { store.isKept(s) ? { m.addItem(withTitle: "Kept", action: nil, keyEquivalent: "") }() : add("Keep (Otherwise in the Trash After \(choices.daysText.capitalized))", #selector(keepShot)) }
        add("Look Closer", #selector(closer)); add("Show in Finder", #selector(reveal)); return m
    }
    @objc private func keepShot(_ i: NSMenuItem) { if let u = i.representedObject as? URL, let s = store.recent().first(where: { $0.url == u }), let k = store.keep(s) { strip?.moved(s, to: k); strip?.show(store.recent()) } }
    @objc private func closer(_ i: NSMenuItem) { if let u = i.representedObject as? URL, let s = strip, let x = s.all.first(where: { $0.url == u }) { s.look(at: x) } }
    @objc private func reveal(_ i: NSMenuItem) { if let u = i.representedObject as? URL { close(); NSWorkspace.shared.activateFileViewerSelecting([u]) } }

    // MARK: Look closer, and short messages

    var peeking: Bool { peekPanel != nil }
    func peek(_ shot: Shot?) {
        peekPanel?.orderOut(nil); peekPanel = nil
        guard let shot, let p = panel, let scr = p.screen?.visibleFrame, let v = Preview(shot, strip: strip, room: Self.room(p.frame, in: scr)) else { return }
        let q = Panel(size: v.frame.size, keyed: false); q.contentView = v; strip?.preview = v      // never the key window: the keys stay with the strip
        q.setFrameOrigin(Self.beside(p.frame, v.frame.size, in: scr)); q.orderFrontRegardless(); peekPanel = q
    }
    /// The preview stands above the strip, or below it when the strip is near the top of the screen. Never over the edge.
    private static func above(_ f: NSRect, in s: NSRect) -> Bool { let up = s.maxY - f.maxY, down = f.minY - s.minY; return up >= 320 || up >= down }
    static func room(_ f: NSRect, in s: NSRect) -> NSSize { NSSize(width: min(1100, s.width * 0.7), height: (above(f, in: s) ? s.maxY - f.maxY : f.minY - s.minY) - 14 - 24) }
    static func beside(_ f: NSRect, _ z: NSSize, in s: NSRect) -> NSPoint { NSPoint(x: min(max(f.midX - z.width / 2, s.minX + 8), s.maxX - z.width - 8), y: above(f, in: s) ? f.maxY + 14 : f.minY - 14 - z.height) }
    /// Long enough to read. With `stay`, or when it asks you to press something, there is something to do: ten seconds, or until the next thing you do with Handful.
    static func time(_ s: String, stay: Bool) -> Double { stay || s.range(of: "press ", options: .caseInsensitive) != nil ? 10 : max(3, 1.5 + 0.3 * Double(s.split(separator: " ").count)) }
    func hush() { toast?.orderOut(nil); toast = nil }
    func say(_ s: String, stay: Bool = false) {
        if let onSay { return onSay(s) }
        hush()
        let l = NSTextField(labelWithAttributedString: Look.text(s, 14, .medium)); l.sizeToFit()
        let v = Plate(NSSize(width: l.frame.width + 32, height: 42), radius: 12); l.setFrameOrigin(NSPoint(x: 16, y: (42 - l.frame.height) / 2)); v.addSubview(l)
        let p = Panel(size: v.frame.size); p.contentView = v; p.ignoresMouseEvents = true
        let f = NSScreen.main?.frame ?? .zero; p.setFrameOrigin(NSPoint(x: f.midX - v.frame.width / 2, y: f.minY + 260)); p.orderFrontRegardless(); toast = p
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.time(s, stay: stay)) { [weak self, weak p] in p?.orderOut(nil); if self?.toast === p { self?.toast = nil } }
    }
}
