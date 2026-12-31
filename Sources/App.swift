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
    let store: Store, watcher: ClipboardWatcher, chat: ChatBox, board: NSPasteboard, hot = HotKeys(), loan: Loan, prefs: UserDefaults, cache: URL, sent: URL
    /// Everything can be swapped for a test: the clipboard, the way to T3, the folders.
    init(store: Store = Store(), prefs: UserDefaults = .standard, board: NSPasteboard = .general, chat: ChatBox = ChatBox(), cache: URL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("Handful"), sent: URL = Store.t3Pictures) {
        self.sent = sent; self.board = board; self.store = store; self.prefs = prefs; self.chat = chat; self.cache = cache; watcher = ClipboardWatcher(board: board); loan = Loan(board)
    }
    var onSay: ((String) -> Void)?      // a test listens here, then nothing is shown
    // Each on a line of its own: Swift 6.4 mixes up two closures that are declared in one go.
    var may: (String?) -> Bool = Access.may
    var inFront: () -> NSRunningApplication? = { NSWorkspace.shared.frontmostApplication }
    var t3App: () -> NSRunningApplication? = { NSRunningApplication.runningApplications(withBundleIdentifier: App.t3).first }
    /// The chat app you were in last. ⌥⇧S and ⌥X from another app go there. T3 when nothing is known yet.
    var lastChat = App.t3
    var running: (String) -> NSRunningApplication? = { NSRunningApplication.runningApplications(withBundleIdentifier: $0).first }
    var browser: (NSRunningApplication?) -> ChatApp? = { Browser.isOne($0?.bundleIdentifier) ? Browser.files : nil }
    /// What the files have to fit: the chat app in front, else what a website takes.
    private var fits: ChatApp? { known(target) ?? browser(target) }
    /// Where a screenshot goes: the chat in front, else the one you used last, else one that is open.
    func destination() -> (app: NSRunningApplication, chat: ChatApp)? {
        if let a = target, let c = known(a) { return (a, c) }
        for b in [lastChat, Self.t3] + ChatApp.all.flatMap(\.bundles) { if let c = ChatApp.of(b), let a = b == Self.t3 ? t3App() : running(b) { return (a, c) } }
        return nil
    }
    private(set) var panel: Panel?, strip: Strip?, peekPanel: Panel?, toast: Panel?, keys: KeysWindow?, guide: GuideWindow?
    private var item: NSStatusItem?, watched: [URL: DispatchSourceFileSystemObject] = [:], waiting: [URL: DispatchWorkItem] = [:], follow: Timer?
    private var target: NSRunningApplication?, home = NSPoint.zero, asked = false, met: pid_t?

    func applicationDidFinishLaunching(_ n: Notification) {
        let i = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        i.button?.image = NSImage(systemSymbolName: "photo.stack", accessibilityDescription: "Handful")
        let m = NSMenu(); m.delegate = self; i.menu = m; item = i
        applyLook()
        watcher.onPicture = { [weak self] png in guard let self, self.store.saveClipboard(png: png) != nil else { return }; self.fresh() }
        watcher.start(); tidy(); watch(store.savedFolder) { [weak self] in self?.fresh() }; findPasted(); Thumbs.warm(store.recent())
        Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in self?.tidy() }
        for s in Shortcut.allCases where !bind(s) { say("Another app uses \(s.combo().label). Choose other keys in Keyboard Shortcuts.", stay: true) }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            if let a = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication, let b = a.bundleIdentifier, ChatApp.of(b) != nil { self?.lastChat = b; self?.chat.wake(a.processIdentifier, b) }
        }
        if let a = NSRunningApplication.runningApplications(withBundleIdentifier: Self.t3).first { chat.wake(a.processIdentifier) }
        if ChatApp.t3.here() != nil, !Access.may(Self.t3), !prefs.bool(forKey: "guided") { prefs.set(true, forKey: "guided"); showGuide() }     // once by itself, after that from the menu
        if !prefs.bool(forKey: "started"), Bundle.main.bundlePath.contains("/Applications/") {     // first start from Applications, not from the download: start with the Mac, so no screenshot is missed
            prefs.set(true, forKey: "started"); try? SMAppService.mainApp.register()
        }
        if CommandLine.arguments.contains("--show") { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.open() } }
    }

    func applicationWillTerminate(_ n: Notification) { chat.stop(); chat.giveBack() }

    // MARK: Shortcuts

    @discardableResult
    private func bind(_ s: Shortcut) -> Bool { hot.set(s.rawValue, s.combo()) { [weak self] in switch s { case .open: self?.toggle(); case .newest: self?.addNewest(); case .shoot: self?.shoot(); case .choose: self?.shoot(choose: true) } } }
    /// Tries the new keys. If macOS refuses them, the old ones come back.
    private func change(_ s: Shortcut, _ c: Combo?) -> Bool {
        let old = s.combo(); s.save(c); if bind(s) { return true }
        s.save(old); bind(s); return false
    }
    func showKeys() {
        close()
        if keys == nil {
            keys = KeysWindow(changed: { [weak self] in self?.change($0, $1) ?? false }, pause: { [weak self] off in Shortcut.allCases.forEach { off ? self?.hot.drop($0.rawValue) : { _ = self?.bind($0) }($0) } })
            keys?.center()
        }
        keys?.makeKeyAndOrderFront(nil)
    }

    // MARK: Menu bar

    func menuNeedsUpdate(_ m: NSMenu) {
        m.removeAllItems()
        func add(_ t: String, _ a: Selector?, on: Bool? = nil, to n: NSMenu? = nil, tag: Int = 0) { let i = (n ?? m).addItem(withTitle: t, action: a, keyEquivalent: ""); i.target = self; i.tag = tag; if let on { i.state = on ? .on : .off } }
        // The same names as in the shortcuts window and the README. ⌥⇧S does something else in T3 than from another app, so its name says which
        add("Show Screenshots   \(Shortcut.open.combo().label)", #selector(openFromMenu)); add("\(known(inFront()) != nil ? "Add Newest Screenshot" : "Add New Screenshots")   \(Shortcut.newest.combo().label)", #selector(newestFromMenu)); add("Take Screenshot, Add to Chat   \(Shortcut.shoot.combo().label)", #selector(shootFromMenu)); add("Take Screenshot, Choose Chat   \(Shortcut.choose.combo().label)", #selector(chooseFromMenu))
        add("Keyboard Shortcuts…", #selector(keysFromMenu)); m.addItem(.separator())
        // Only the AI apps on this Mac. Without permission everything still works: it copies, and you press ⌘V.
        for (n, c) in ChatApp.all.enumerated() { guard let b = c.here() else { continue }; let may = Access.may(b); add(may ? "Handful Can Add to \(c.full)" : "Let Handful Add to \(c.full)…", may ? nil : #selector(allow), on: may, tag: n) }
        add("Open at Login", #selector(login), on: SMAppService.mainApp.status == .enabled)
        let look = NSMenu(); for (n, t) in ["Same as the Mac", "Light", "Dark"].enumerated() { add(t, #selector(setLook), on: prefs.integer(forKey: "look") == n, to: look, tag: n) }
        let l = m.addItem(withTitle: "Appearance", action: nil, keyEquivalent: ""); l.submenu = look
        add("Show Handful's Pictures in Finder", #selector(showFolder)); m.addItem(.separator())
        m.addItem(withTitle: "Quit Handful", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
    }
    @objc private func openFromMenu() { DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { self.open() } }
    @objc private func newestFromMenu() { DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { self.addNewest() } }
    @objc private func shootFromMenu() { DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { self.shoot() } }
    @objc private func chooseFromMenu() { DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { self.shoot(choose: true) } }
    @objc private func keysFromMenu() { DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { self.showKeys() } }
    @objc private func allow(_ i: NSMenuItem) { let b = ChatApp.all[i.tag].here(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { self.showGuide(b ?? Self.t3) } }
    /// The steps for the macOS on this Mac.
    func showGuide(_ bundle: String = App.t3) {
        guide?.close()      // each app has its own steps
        guide = GuideWindow(bundle: bundle, done: { [weak self] in if let a = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first { self?.chat.wake(a.processIdentifier, bundle) } })
        guide?.show()
    }
    @objc private func showFolder() { NSWorkspace.shared.activateFileViewerSelecting([store.clipFolder]) }
    @objc private func setLook(_ i: NSMenuItem) { prefs.set(i.tag, forKey: "look"); applyLook() }
    private func applyLook() { NSApp.appearance = [nil, NSAppearance(named: .aqua), NSAppearance(named: .darkAqua)][min(2, prefs.integer(forKey: "look"))] }
    @objc private func login() { do { SMAppService.mainApp.status == .enabled ? try SMAppService.mainApp.unregister() : try SMAppService.mainApp.register() } catch { say("Couldn't change Open at Login. Look in System Settings, General, Login Items.", stay: true) } }

    private func tidy() { store.tidy(); Store.tidyCopies(cache) }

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
    private var inT3: Bool { known(target) == .t3 }
    /// Only in a chat app that Handful knows. Anywhere else a paste can land in nothing, with the clipboard taken back after it. On an older macOS the OK is for every app, so that alone says nothing.
    var pastes: Bool { known(target) != nil && may(target?.bundleIdentifier) }
    func toggle() { panel == nil ? open() : close() }

    func open() {
        guard panel == nil else { return }
        hush(); if guide?.allowed == true { guide?.close() }
        watcher.check(now: true); findPasted(); watch(store.savedFolder) { [weak self] in self?.fresh() }; target = inFront()
        let win = Self.window(of: target) ?? NSScreen.main?.visibleFrame ?? .zero, id = target?.bundleIdentifier ?? "", docks = self.known(target)?.box != nil && may(id), known = docks ? remembered(win) : nil
        let size = NSSize(width: known.map { $0.width - 2 * Self.inset } ?? max(420, min(692, win.width - 32)), height: Strip.height)
        let s = Strip(width: size.width, host: self); s.docked = known != nil; s.show(store.recent())
        let p = Panel(size: size), clip = NSView(frame: NSRect(origin: .zero, size: size)); clip.wantsLayer = true; clip.layer?.masksToBounds = true; clip.addSubview(s); s.autoresizingMask = [.width, .height]
        p.contentView = clip; p.isMovableByWindowBackground = known == nil; p.hasShadow = known == nil; p.delegate = self
        panel = p; strip = s
        if let b = known { p.setFrame(Self.dock(b), display: false) } else { placeLoose(win) }
        appear(s, docked: known != nil)
        p.makeKeyAndOrderFront(nil); p.makeFirstResponder(s)
        if !inT3, let a = target, let b = a.bundleIdentifier, self.known(a) != nil { chat.wake(a.processIdentifier, b, soon: true) }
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

    func copy(_ shots: [Shot]) { copy(shots, "") }
    /// `instead` is what it says when copying was not the plan: what happened, and what to do now.
    private func copy(_ shots: [Shot], _ instead: String) {
        let boxes = strip?.boxes ?? [:], app = fits, cache = cache
        close()     // first, because a big picture with boxes needs a moment
        work.async {
            let urls = Self.files(shots, boxes, for: app, cache: cache)
            DispatchQueue.main.async {
                guard !urls.isEmpty else { return self.say(Self.lost(shots.count)) }      // your clipboard stays as it is
                self.watcher.check(now: true); Paster.write(urls, to: self.board); self.loan.leave(); self.watcher.ignoreCurrent()
                self.say(instead.isEmpty ? Self.copied(urls.count, of: shots.count) + (app?.note(urls.count) ?? "") : instead, stay: !instead.isEmpty)
            }
        }
    }
    /// The newest one goes straight into the chat, without the strip. From another app T3 comes to the front, and everything new goes along: you took those there, for the chat.
    func addNewest() {
        close(); hush(); watcher.check(now: true); target = inFront()
        let list = store.recent(); guard let s = list.first else { return store.blocked ? say("Handful can't read your screenshot folder. Allow it in System Settings, Files & Folders.", stay: true) : say("No screenshots yet") }
        if known(target) != nil { return paste([s]) }
        let new = Array(Store.fresh(list) { store.usedIn($0) != nil }.reversed()), shots = new.isEmpty && store.usedIn(s) == nil ? [s] : new
        guard !shots.isEmpty else { return say("No new screenshots to add.") }
        bring(shots)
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
    /// With `choose` it does not go into the chat that is open: it is copied, and T3 comes with its search, for another chat or a new one.
    func shoot(choose: Bool = false) {
        guard !shooting else { return }
        close(); hush(); watcher.check(now: true); target = inFront()
        guard mayShoot() else {
            let again = prefs.bool(forKey: "askedShoot"); prefs.set(true, forKey: "askedShoot"); askShoot(again)
            return say("\(again ? "Turn on Handful in this list" : "macOS now asks about screen recording. Turn on Handful"), then press \((choose ? Shortcut.choose : .shoot).combo(prefs).label) again.", stay: true)
        }
        let to = FileManager.default.temporaryDirectory.appendingPathComponent("handful-\(UUID().uuidString).png"); shooting = true
        capture(to) { [weak self] in
            guard let self else { return }; self.shooting = false; defer { try? FileManager.default.removeItem(at: to) }
            guard let png = try? Data(contentsOf: to), !png.isEmpty else { return }
            guard let u = self.store.saveClipboard(png: png), let s = self.store.recent().first(where: { $0.url.lastPathComponent == u.lastPathComponent }) else { return self.say("Couldn't save the screenshot. Try again.") }
            self.fresh(); choose ? self.offer(s) : self.bring([s])
        }
    }
    /// On the clipboard to stay, because you paste it yourself once you are in the right chat. That paste is what marks it as used.
    private func offer(_ s: Shot) {
        guard let to = destination() else { return copy([s], none) }
        let name = to.chat.full
        ready([s], for: to.chat) { _ in
            if to.app.bundleIdentifier != "com.openai.chat", let l = to.chat.fresh.flatMap(URL.init(string:)), self.link(l) { return self.say("Copied. Press ⌘V in the new \(name) chat.", stay: true) }
            self.chat.raise(to.app) { ok in
                guard ok else { return self.say(Self.away(name), stay: true) }
                guard to.chat == .t3 else { return self.say("Copied. Go to a chat, then press ⌘V.", stay: true) }
                self.chat.search(to.app.processIdentifier) { self.say($0 ? "Copied. Choose a chat, then press ⌘V." : "Copied. Go to a chat, then press ⌘V.", stay: true) }
            }
        }
    }
    /// On the clipboard to stay, in a size this app takes.
    private func ready(_ shots: [Shot], for app: ChatApp, then: @escaping (Int) -> Void) {
        let cache = cache
        work.async {
            let urls = Self.files(shots, [:], for: app, cache: cache)
            DispatchQueue.main.async {
                guard !urls.isEmpty else { return self.say(Self.lost(shots.count)) }
                self.watcher.check(now: true); Paster.write(urls, to: self.board); self.loan.leave(); self.watcher.ignoreCurrent(); then(urls.count)
            }
        }
    }

    // Each time the pictures are on the clipboard already, so ⌘V is all that is left to do.
    static func closed(_ n: String) -> String { "\(n) is not open. Open it, then press ⌘V." }
    static func away(_ n: String) -> String { "Couldn't switch to \(n). Go there and press ⌘V." }
    static func left(_ n: String) -> String { "\(n) didn't stay in front. Go there and press ⌘V." }
    static func refused(_ n: String) -> String { "Couldn't paste into \(n). Click in the message box, then press ⌘V." }
    static let noBox = "No message box found. Open a chat, then press ⌘V.", noCursor = "Not added yet. Click in the message box, then press ⌘V.", changed = "Not added: the clipboard changed. Try again."
    /// No AI app is open. Somebody who never had T3 Code does not see its name.
    private var none: String { hasT3() ? Self.closed(ChatApp.t3.full) : "" }

    var link: (URL) -> Bool = { NSWorkspace.shared.open($0) }
    var hasT3: () -> Bool = { ChatApp.t3.here() != nil }
    /// Into the AI app you used last, wherever you are now. Without permission for that app it still comes to the front, and you press ⌘V.
    private func bring(_ shots: [Shot]) {
        guard let to = destination() else { return copy(shots, none) }
        let name = to.chat.name, full = to.chat.full
        guard may(to.app.bundleIdentifier ?? Self.t3) else {
            if to.chat == .t3 { copy(shots, "Copied. Go to T3 Code and press ⌘V."); if !asked { asked = true; showGuide() }; return }
            return ready(shots, for: to.chat) { n in
                self.store.markUsed(shots, app: name)
                self.chat.raise(to.app) { ok in self.say(ok ? Self.copied(n, of: shots.count) + to.chat.note(n) : Self.away(full), stay: !ok) }
            }
        }
        chat.raise(to.app) { [weak self] ok in
            guard let self else { return }; guard ok else { return self.copy(shots, Self.away(full)) }
            self.target = to.app; self.send(shots, to: to.app.processIdentifier, name, chatty: to.chat == .t3, seconds: 4, back: to.app)
        }
    }
    func paste(_ shots: [Shot]) {
        guard pastes else {
            let t3 = inT3; store.markUsed(shots, app: targetName); copy(shots)
            if t3, !asked { asked = true; showGuide() }
            return
        }
        send(shots, to: target?.processIdentifier, targetName, chatty: inT3)
    }
    func send(_ shots: [Shot], to pid: pid_t?, _ name: String, chatty: Bool, seconds: Double = 1.5, back: NSRunningApplication? = nil) {
        let cache = cache, boxes = strip?.boxes ?? [:], app: ChatApp? = chatty ? .t3 : known(target), bundle = target?.bundleIdentifier
        close()     // first, because a picture over 10 MB needs half a second to get smaller
        work.async {
            let urls = Self.files(shots, boxes, for: app ?? self.browser(self.target), cache: cache)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { self.lend(urls, to: pid, name, shots, app, bundle, seconds, back) }
        }
    }
    private let work = DispatchQueue(label: "handful.files", qos: .userInitiated)      // one after the other, so two in a row stay in order
    private func lend(_ urls: [URL], to pid: pid_t?, _ name: String, _ shots: [Shot], _ app: ChatApp?, _ bundle: String?, _ seconds: Double, _ back: NSRunningApplication?) {
        guard !urls.isEmpty else { return say(Self.lost(shots.count)) }
        watcher.check(now: true); let turn = loan.take(urls); watcher.ignoreCurrent()
        func yours(_ why: String) { guard loan.has(turn) else { return say(Self.changed, stay: true) }; loan.leave(turn); say(why, stay: true) }     // "press ⌘V" only while our pictures are still on it
        var back = back; let full = app?.full ?? name
        func press() {
            // Another app took the front back? Once more, but only when it was Handful that brought T3 there
            if let t = back, loan.has(turn), inFront()?.processIdentifier != pid { back = nil; chat.trace("\(name) lost the front, once more"); return chat.raise(t) { $0 ? into() : yours(Self.left(full)) } }
            guard loan.has(turn) else { chat.trace("not pasted: the clipboard is not ours any more"); return yours("") }
            guard let pid, inFront()?.processIdentifier == pid else { chat.trace("not pasted: in front \(inFront()?.bundleIdentifier ?? "nothing")"); return yours(Self.left(full)) }
            chat.paste(into: pid) { ok in
                self.store.markUsed(shots, app: name); if ok, let n = app?.note(urls.count), !n.isEmpty { self.say(String(n.dropFirst())) }
                guard ok else { self.chat.trace("not pasted: the Paste of \(name) did not answer"); return yours(Self.refused(full)) }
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
        if s.fromClipboard { store.isKept(s) ? { m.addItem(withTitle: "Kept", action: nil, keyEquivalent: "") }() : add("Keep (Otherwise in the Trash After 2 Days)", #selector(keepShot)) }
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
    /// Long enough to read. With `stay` there is something to do that you did not plan on: ten seconds, or until the next thing you do with Handful.
    static func time(_ s: String, stay: Bool) -> Double { stay ? 10 : max(3, 1.5 + 0.3 * Double(s.split(separator: " ").count)) }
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
