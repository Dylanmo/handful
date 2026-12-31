import AppKit
import Carbon.HIToolbox
import Combine
import ServiceManagement
import SwiftUI

/// The seven parts of the settings window, in the order of the row on top.
enum Part: String, CaseIterable {
    case apps = "Apps", permissions = "Permissions", shortcuts = "Shortcuts", screenshots = "Screenshots", general = "General", how = "How it works", about = "About"
    var symbol: String { switch self { case .apps: return "square.grid.2x2"; case .permissions: return "hand.raised"; case .shortcuts: return "keyboard"; case .screenshots: return "camera.viewfinder"; case .general: return "slider.horizontal.3"; case .how: return "play.circle"; case .about: return "person" } }
}

/// The icon of the app on this Mac. An app that is not here has its own logo too, from the pictures that come with Handful.
enum Icons {
    private static var kept: [String: NSImage] = [:]
    static func of(_ c: ChatApp) -> NSImage { named(c.name) { c.here().flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) } } ?? NSImage(named: NSImage.applicationIconName)! }
    static var browser: NSImage { named("browser") { NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://example.org")!) } ?? NSImage(systemSymbolName: "globe", accessibilityDescription: nil)! }
    static var handful: NSImage { Res.url("Handful.icns").flatMap { NSImage(contentsOf: $0) } ?? NSImage(named: NSImage.applicationIconName)! }
    private static func named(_ n: String, _ at: () -> URL?) -> NSImage? {
        if let i = kept[n] { return i }
        let i = at().map { NSWorkspace.shared.icon(forFile: $0.path) } ?? Res.url("apps/\(n.lowercased()).png").flatMap { NSImage(contentsOf: $0) }; i?.size = NSSize(width: 64, height: 64); kept[n] = i; return i
    }
}

/// What the settings window shows, and what its buttons do.
final class SettingsModel: ObservableObject {
    unowned let app: App
    init(_ a: App) { app = a; part = Part(rawValue: a.prefs.string(forKey: "settingsPart") ?? "") ?? .apps }

    @Published var part: Part { didSet { guard part != oldValue else { return }; app.prefs.set(part.rawValue, forKey: "settingsPart"); stop(); note = ""; said = "" } }
    /// The permission you look at: the name of an app, "all" for older versions of macOS, or "shot".
    @Published var thing = ""
    @Published private(set) var may: [String: Bool] = [:]
    @Published var recording: Slot?
    @Published var note = ""
    @Published var said = ""
    // Swapped in a test, to see another version of macOS.
    var era = Access.era(), version = ProcessInfo.processInfo.operatingSystemVersion
    var login: () -> SMAppService.Status = { SMAppService.mainApp.status }
    var setLogin: (Bool) throws -> Void = { $0 ? try SMAppService.mainApp.register() : try SMAppService.mainApp.unregister() }
    var lost: (Combo) -> String? = { c in Letters.layout().flatMap { Letters.lost(c, $0) } }
    var keyboard: () -> String = { Letters.layout()?.name ?? "" }
    var taken: (Combo) -> String? = { Taken.by($0) }

    var c: Choices { app.choices }
    var on: [ChatApp] { app.apps() }
    func key(_ s: Shortcut) -> String { s.combo(app.prefs).label }
    var keys: [String: String] { ["open": key(.open), "newest": key(.newest), "shoot": key(.shoot), "choose": key(.choose)] }
    /// Changes something and shows it at once.
    func set(_ f: () -> Void) { objectWillChange.send(); f() }

    // MARK: Apps

    /// Where ⌥X goes from any other app.
    var to: ChatApp? {
        let on = on; if on.count > 1, c.rule == .same, let h = on.first(where: { $0.name == c.home }) { return h }
        let l = c.byUse(on); return l.first { app.opened($0) != nil } ?? l.first
    }
    var lastUsed: ChatApp? { let l = c.byUse(on); return l.first { app.opened($0) != nil } ?? l.first }
    func choose(_ r: Choices.Rule) { set { if r == .same, !on.contains(where: { $0.name == c.home }) { c.home = lastUsed?.name }; c.rule = r } }
    /// Under "Ask each time": the keys of the row.
    static func press(_ n: Int) -> String { n > 3 ? "Press 1 to \(n)" : "Press 1\(n > 2 ? ", 2" : "") or \(n)" }
    func turn(_ a: ChatApp, _ on: Bool) { set { app.turn(a, on: on) }; look() }

    // MARK: Permissions

    var perApp: Bool { era == .perApp }
    var things: [String] { (perApp ? on.map(\.name) : on.isEmpty ? [] : ["all"]) + ["shot"] }
    /// The one you clicked, else the first that is not allowed yet.
    var what: String { let t = things; return t.contains(thing) ? thing : t.first { !ok($0) } ?? t[0] }
    func ok(_ t: String) -> Bool { may[t == "shot" || perApp ? t : "all"] ?? false }
    func chat(_ t: String) -> ChatApp? { ChatApp.all.first { $0.name == t } }
    /// As this Mac shows it: "T3 Code (Beta)".
    func shown(_ a: ChatApp) -> String {
        guard let b = app.here(a), let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: b) else { return a.full }
        let n = FileManager.default.displayName(atPath: u.path); return n.hasSuffix(".app") ? String(n.dropLast(4)) : n
    }
    /// It was allowed, and now it is not.
    func ended(_ t: String) -> Bool { !ok(t) && (chat(t).flatMap { app.here($0) }.map(c.hadBefore) ?? false) }
    /// In macOS's own list it does not matter whether you turned the app on here.
    var kind: StepBook.Kind { let t = what; return t == "shot" ? .screen : !perApp ? .switch : ChatApp.all.contains { $0.name != t && may[$0.name] == true } ? .more : .first }
    var steps: StepBook? { StepBook.make(kind, app: chat(what).map(shown) ?? "", era: era) }
    /// The steps in the window. As long as macOS still has to ask, the blue button there has another name.
    var windowSteps: StepBook? {
        guard let b = steps, asks, let one = b.steps.first else { return steps }; let c = b.clip
        let l = [ClipBook.Step(t: "Click “Ask for Permission” below", s: "macOS then asks. Click “Open System Settings” in that question.", at: one.at, still: one.still)] + b.steps.dropFirst()
        return StepBook(book: b.book, clip: ClipBook.Clip(id: c.id, title: c.title, line: c.line, say: l.map { $0.t + "." }.joined(separator: " "), dur: c.dur, stills: c.stills, coming: c.coming, keys: c.keys, n: c.n, steps: l), steps: l)
    }
    var versionText: String { "\(version.majorVersion).\(version.minorVersion)\(version.patchVersion > 0 ? ".\(version.patchVersion)" : "")" }
    /// macOS asks by itself only the first time for screenshots, and never in a good way from 27.3: its question offers "Allow Until Tomorrow".
    var asks: Bool { !ok(what) && (what == "shot" ? !app.prefs.bool(forKey: "askedShoot") : !perApp) }
    func openPage() {
        let t = what, done = ok(t)
        if t == "shot" { if asks { app.prefs.set(true, forKey: "askedShoot"); app.askShoot(false) } else { NSWorkspace.shared.open(Access.screenSettings) } }
        else if asks { Access.ask(App.t3) } else { NSWorkspace.shared.open(Access.settings) }
        thing = t; if !done { app.showCard() }
    }

    private let work = DispatchQueue(label: "handful.may", qos: .userInitiated); private var busy = false
    /// The user can change a permission at any time, so it is read again while the window is open. Not on the main thread: for screenshots a fresh copy of Handful has to start.
    func look(now: Bool = false) {
        let ask = app.may, shoot = app.mayShoot, perApp = perApp, list = ChatApp.all.compactMap { c in app.here(c).map { (c.name, $0) } }
        func read() -> [String: Bool] { var m = ["shot": shoot()]; if perApp { for (n, b) in list { m[n] = ask(b) } } else { m["all"] = ask(nil) }; return m }
        func take(_ m: [String: Bool]) { guard m != may else { return }; for (n, b) in list where m[n] == true { c.had(b); if may[n] == false, let a = app.running(b) { app.chat.wake(a.processIdentifier, b) } }; may = m }
        if now { return take(read()) }
        guard !busy else { return }; busy = true
        work.async { let m = read(); DispatchQueue.main.async { self.busy = false; take(m) } }
    }

    // MARK: Shortcuts

    private var monitor: Any?
    /// The four, and the letters you lose with them on your keyboard.
    var losing: [(Combo, String)] { Shortcut.allCases.map { $0.combo(app.prefs) }.compactMap { c in lost(c).map { (c, $0) } } }
    func more(_ s: Shortcut) -> String {
        let on = on, one = on.count == 1 ? on[0] : nil
        switch s {
        case .open: return "Press again to close"
        case .newest: return "In an AI app only the newest, elsewhere all new ones"
        case .shoot: return on.isEmpty ? "Copies it, you press ⌘V" : one.map { "Goes into the open chat in \($0.full)" } ?? (c.rule == .ask ? "Into the open chat. From another app: you choose which one" : "Into the open chat. From another app: to \(to?.full ?? "the one you used last")")
        case .choose: return on.isEmpty ? "Copies it, you press ⌘V" : one.map { $0 == .t3 ? "Choose a chat in T3 Code, then press ⌘V" : $0.fresh != nil ? "Opens a new chat in \($0.full), then press ⌘V" : "Go to a chat in \($0.full), then press ⌘V" } ?? "Choose an app and a chat, then press ⌘V"
        }
    }
    func record(_ s: Slot) {
        let again = recording == s; stop(); note = ""; guard !again else { return }
        recording = s; note = "Press the new keys. Esc keeps the old ones."; if case .app = s, s.combo(app.prefs) != nil { note = "Press the new keys. ⌫ removes them." }
        app.pause(true); monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in self?.take(e); return nil }
    }
    func take(_ e: NSEvent) {
        guard let s = recording else { return }; let bare = e.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty
        if e.keyCode == 53, bare { stop(); note = ""; return }
        if case .app = s, [51, 117].contains(e.keyCode), bare { stop(); _ = app.change(s, nil); note = "Removed."; return }
        guard let k = Combo(e) else { note = "Use it together with ⌘, ⌥ or ⌃."; return }
        let same = Slot.all.filter { $0 != s && $0.combo(app.prefs) == k }
        if let o = same.first(where: app.live) { note = "\(k.label) is already used for “\(o.title)”. Press other keys."; return }
        if let who = taken(k) { note = "\(k.label) is used by \(who). Press other keys."; return }
        stop(); same.forEach { $0.save(nil, app.prefs) }      // of an app that is turned off: you can't see that one, and you want the keys here
        note = app.change(s, k) ? "\(k.label) works from now on." : "\(k.label) is taken by another app. The old one stays."
    }
    func stop() { if let m = monitor { NSEvent.removeMonitor(m); monitor = nil }; if recording != nil { recording = nil; app.pause(false) } }
    /// All of these at once, or none.
    private func change(_ all: [(Slot, Combo?)], _ said: String) {
        stop(); let bad = app.change(all); note = bad.isEmpty ? said : "\(bad.map(\.label).joined(separator: " and ")) can't be used: another app has \(bad.count == 1 ? "it" : "them"). Your shortcuts stay as they were."
    }
    func normal() { change(Slot.all.map { ($0, nil) }, "Back to ⌥S, ⌥⇧S, ⌥X and ⌥⇧X.") }
    /// The same keys with Control added, only where you lose a letter: that types nothing on any keyboard.
    func keepLetters() {
        let new = Shortcut.allCases.compactMap { s -> (Slot, Combo?)? in let k = s.combo(app.prefs); return lost(k) == nil ? nil : (.main(s), Combo(key: k.key, mods: k.mods | controlKey)) }
        if let o = Slot.all.first(where: { s in app.live(s) && !new.contains { $0.0 == s } && new.contains { $0.1 == s.combo(app.prefs) } }) { note = "\(o.combo(app.prefs)?.label ?? "") is already used for “\(o.title)”. Change that one first."; return }
        change(new, "Changed. Your letters work again.")
    }

    // MARK: Screenshots, General

    /// In Apps, because that part opens first and saving is on from the start.
    var saving: String? { c.saves ? "Handful also saves pictures you copy, for \(c.daysText). To turn this off, go to Settings, Screenshots." : nil }

    var own: String { let o = app.store.own(); return o.count == 0 ? "No pictures now" : "\(o.count) picture\(o.count == 1 ? "" : "s"), \(ByteCountFormatter.string(fromByteCount: Int64(o.bytes), countStyle: .file))" }
    func empty() { let n = app.store.own().count, left = app.store.emptyOwn(); set { said = left == 0 ? "\(n) moved to the Trash." : "\(left) of \(n) couldn't be moved. Move them yourself: click Show in Finder." } }
    func setDays(_ n: Int) { set { c.days = n } }
    var look: Int { app.prefs.integer(forKey: "look") }
    func turnLogin(_ on: Bool) {
        let bad = "Couldn't change it. Look in System Settings, General, Login Items."
        do { try setLogin(on); set { said = on && login() == .requiresApproval ? "macOS has it turned off. Turn on Handful in System Settings, General, Login Items." : "" } } catch { set { said = bad } }
    }
}

/// A Mac settings window: the parts in a row on top, the name of the open part as title, no minimise or zoom. It takes the keys without making Handful the app in front, so it also works over an app in full screen.
final class SettingsWindow: NSPanel, NSToolbarDelegate, NSWindowDelegate {
    static let wide: CGFloat = 680
    private let model: SettingsModel, scroll = NSScrollView(), host: NSHostingView<AnyView>
    private var timer: Timer?, watch: Any?
    override var canBecomeKey: Bool { true }

    init(_ m: SettingsModel) {
        model = m; host = NSHostingView(rootView: AnyView(EmptyView()))
        super.init(contentRect: NSRect(x: 0, y: 0, width: Self.wide, height: 600), styleMask: [.titled, .closable, .nonactivatingPanel], backing: .buffered, defer: false)
        isReleasedWhenClosed = false; isFloatingPanel = false; level = .normal; hidesOnDeactivate = false; collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]; delegate = self; backgroundColor = Look.win
        let bar = NSToolbar(identifier: "settings"); bar.delegate = self; bar.displayMode = .iconAndLabel; bar.allowsUserCustomization = false; toolbarStyle = .preference; toolbar = bar
        scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true; scroll.verticalScrollElasticity = .none; scroll.documentView = host; contentView = scroll
        // The part says how high it is, also when a line comes in it or a list opens. Asking the view for its size is one part behind.
        host.rootView = AnyView(SettingsRoot(m: m).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { [weak self] h in self?.fit(h) })
        watch = m.$part.receive(on: DispatchQueue.main).sink { [weak self] p in self?.title = p.rawValue; self?.toolbar?.selectedItemIdentifier = .init(p.rawValue); self?.scroll.contentView.scroll(to: .zero) }
        title = m.part.rawValue; bar.selectedItemIdentifier = .init(m.part.rawValue); fit(host.fittingSize.height); center()
    }
    func toolbarAllowedItemIdentifiers(_ t: NSToolbar) -> [NSToolbarItem.Identifier] { Part.allCases.map { .init($0.rawValue) } }
    func toolbarDefaultItemIdentifiers(_ t: NSToolbar) -> [NSToolbarItem.Identifier] { toolbarAllowedItemIdentifiers(t) }
    func toolbarSelectableItemIdentifiers(_ t: NSToolbar) -> [NSToolbarItem.Identifier] { toolbarAllowedItemIdentifiers(t) }
    func toolbar(_ t: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier, willBeInsertedIntoToolbar f: Bool) -> NSToolbarItem? {
        guard let p = Part(rawValue: id.rawValue) else { return nil }
        let i = NSToolbarItem(itemIdentifier: id); i.label = p.rawValue; i.image = NSImage(systemSymbolName: p.symbol, accessibilityDescription: p.rawValue); i.target = self; i.action = #selector(pick(_:)); return i
    }
    @objc private func pick(_ i: NSToolbarItem) { if let p = Part(rawValue: i.itemIdentifier.rawValue) { model.part = p } }

    /// As high as the part that is open, with the top edge where it was. On a small screen it scrolls.
    private func fit(_ all: CGFloat) {
        let most = ((screen ?? NSScreen.main)?.visibleFrame.height ?? 900) - (frame.height - contentLayoutRect.height) - 24, high = min(all, most)
        host.setFrameSize(NSSize(width: Self.wide, height: all)); guard abs(contentLayoutRect.height - high) > 0.5 else { return }
        var f = frameRect(forContentRect: NSRect(x: 0, y: 0, width: Self.wide, height: high)); f.origin = NSPoint(x: frame.minX, y: frame.maxY - f.height)
        if let s = screen?.visibleFrame { f.origin.y = max(f.minY, s.minY + 4) }
        setFrame(f, display: true, animate: false)
    }
    func show() {
        model.look(); model.set {}; if !isVisible { center() }
        orderFrontRegardless(); makeKey(); timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in guard let self, self.isVisible, [.apps, .permissions].contains(self.model.part) else { return }; self.model.look() }
    }
    func windowDidResignKey(_ n: Notification) { model.stop() }
    func windowWillClose(_ n: Notification) { timer?.invalidate(); timer = nil; model.stop(); model.note = ""; model.said = "" }
    override func performKeyEquivalent(with e: NSEvent) -> Bool {
        if model.recording == nil, e.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command, e.keyCode == 13 { close(); return true }
        return super.performKeyEquivalent(with: e)
    }
    override func cancelOperation(_ s: Any?) { close() }
}
