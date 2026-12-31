import AppKit
import SwiftUI

/// Files that come with the app: clips, logos, pictures. A test without an app around it finds them in the project.
enum Res {
    /// For tools without an app around them, like the one that draws docs/.
    static var more: [URL] = []
    static func url(_ n: String) -> URL? { ([Bundle.main.resourceURL].compactMap { $0 } + more).map { $0.appendingPathComponent(n) }.first { FileManager.default.fileExists(atPath: $0.path) } }
    static let clips: ClipBook? = url("clips.json").flatMap { try? ClipBook.read($0) }
}

/// The steps for one permission, only for the macOS on this Mac (perms.json).
struct StepBook {
    let book: ClipBook, clip: ClipBook.Clip, steps: [ClipBook.Step]
    enum Kind: String { case first, more, `switch`, screen }

    private static let raw = Res.url("perms.json").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
    /// What macOS calls its own buttons: name in our steps, the English word, and where macOS keeps it.
    private static let names: [String: [String]] = ((try? JSONSerialization.jsonObject(with: Data(raw.utf8))) as? [String: Any])?["words"] as? [String: [String]] ?? [:]
    /// The words as this Mac shows them, in its own language. Read from macOS, so they are right also when Apple changes one.
    static let mac: [String: String] = {
        let u = URL(fileURLWithPath: "/System/Library/ExtensionKit/Extensions/SecurityPrivacyExtension.appex/Contents/Resources/Localizable.loctable")
        guard let d = try? Data(contentsOf: u), let all = try? PropertyListSerialization.propertyList(from: d, format: nil) as? [String: Any] else { return [:] }
        return words(all, Locale.preferredLanguages)
    }()
    static func words(_ all: [String: Any], _ languages: [String]) -> [String: String] {
        let lang = Bundle.preferredLocalizations(from: all.keys.filter { all[$0] is [String: Any] && $0 != "LocProvenance" }.sorted(), forPreferences: languages).first ?? "en", t = all[lang] as? [String: Any] ?? [:]
        return names.compactMapValues { $0.count > 1 ? t[$0[1]] as? String : nil }
    }
    private static func fill(_ m: [String: String]) -> ClipBook? {
        let s = m.reduce(raw) { $0.replacingOccurrences(of: "{\($1.key)}", with: $1.value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")) }
        return try? JSONDecoder().decode(ClipBook.self, from: Data(s.utf8))
    }
    /// The drawing keeps the English words, because longer ones do not fit in it. The steps next to it have the words of this Mac.
    static func make(_ k: Kind, app: String, era: Access.Era, mac: [String: String] = mac) -> StepBook? {
        let own = ["app": app, "page": Access.page(era), "ask1": "“Handful” would like to control this", "ask2": era == .classic ? "computer using accessibility features." : "Mac and access your data."]
        let english = names.compactMapValues(\.first)
        guard let b = fill(english.merging(own) { $1 }), let c = b.clips.first(where: { $0.id == k.rawValue }), let t = fill(english.merging(mac) { $1 }.merging(own) { $1 })?.clips.first(where: { $0.id == k.rawValue })?.steps else { return nil }
        return StepBook(book: b, clip: c, steps: t)
    }
}

/// Plays the steps one after the other, and says which one it is at. It cannot see which click you are at, so every step can be clicked to see it again.
final class StepPlayer: ObservableObject {
    @Published private(set) var now: Int?
    let view: ClipView, steps: [ClipBook.Step]
    private var run = 0
    init(_ b: StepBook, icons: [Int: NSImage]) { view = ClipView(b.book, b.clip, keys: [:]); view.icons = icons; steps = b.steps }
    private var still: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    private func end(_ i: Int) -> Double { i + 1 < steps.count ? steps[i + 1].at - 0.05 : view.clip.dur - 0.05 }
    /// With "Reduce motion" on there are only still pictures, one step at a time.
    func all() { if still { return show(((now ?? -1) + 1) % steps.count) }; run += 1; go(0, run) }
    private func go(_ i: Int, _ me: Int) { now = i; view.play(from: steps[i].at, to: end(i)) { [weak self] in guard let self, self.run == me else { return }; if i + 1 < self.steps.count { self.go(i + 1, me) } else { self.now = nil } } }
    func one(_ i: Int) { run += 1; if still { return show(i) }; now = i; view.play(from: steps[i].at, to: end(i)) }
    func show(_ i: Int) { run += 1; now = i; view.hold(steps[i].still) }
    func rest() { run += 1; now = nil; view.stop() }
}

/// The steps in a small card that stays next to System Settings, on top of the other windows. It sees by itself when it is done, and goes away.
final class StepsCard: NSPanel, NSWindowDelegate {
    static let bundle = "com.apple.systempreferences"
    private let model: SettingsModel, back: () -> Void
    private var timer: Timer?, last = NSRect.zero, moved = false, placing = false, ended = false
    override var canBecomeKey: Bool { true }
    init(_ m: SettingsModel, back: @escaping () -> Void) {
        model = m; self.back = back
        super.init(contentRect: NSRect(x: 0, y: 0, width: 424, height: 480), styleMask: [.titled, .closable, .fullSizeContentView, .nonactivatingPanel], backing: .buffered, defer: false)
        title = "Handful"; titleVisibility = .hidden; titlebarAppearsTransparent = true; isReleasedWhenClosed = false; level = .floating; collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]; hidesOnDeactivate = false; isMovableByWindowBackground = true; delegate = self
        for b in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] { standardWindowButton(b)?.isHidden = true }
        let v = NSHostingView(rootView: CardView(m: m) { [weak self] in self?.close() }); v.safeAreaRegions = []; contentView = v; setContentSize(v.fittingSize)
    }
    func show() {
        place(); orderFrontRegardless()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.tick() }
    }
    private func tick() {
        place(); model.look()
        if model.ok(model.what), !ended { ended = true; DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in self?.close() } }
    }
    /// Beside the window of System Settings, also when that moves. Not any more once you dragged the card yourself.
    private func place() {
        guard !moved, let s = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame else { return }
        let w = App.window(of: NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundle).first) ?? .zero
        guard w != last || last == .zero else { return }; last = w
        let scr = NSScreen.screens.first { $0.frame.contains(NSPoint(x: w.midX, y: w.midY)) }?.visibleFrame ?? s
        placing = true; setFrameOrigin(Self.beside(w, frame.size, in: scr)); placing = false
    }
    /// Right of it, else left, else in the corner with the most room. Never off the screen.
    static func beside(_ w: NSRect, _ z: NSSize, in s: NSRect) -> NSPoint {
        let gap: CGFloat = 14, top = min(max(w.maxY - z.height, s.minY + 8), s.maxY - z.height - 8)
        if w == .zero { return NSPoint(x: s.maxX - z.width - 24, y: s.maxY - z.height - 24) }
        if w.maxX + gap + z.width <= s.maxX { return NSPoint(x: w.maxX + gap, y: top) }
        if w.minX - gap - z.width >= s.minX { return NSPoint(x: w.minX - gap - z.width, y: top) }
        return NSPoint(x: s.maxX - w.maxX >= w.minX - s.minX ? s.maxX - z.width - 8 : s.minX + 8, y: s.minY + 8)
    }
    func windowDidMove(_ n: Notification) { if !placing, isVisible, NSEvent.pressedMouseButtons != 0 { moved = true } }
    override func close() { guard timer != nil else { return super.close() }; timer?.invalidate(); timer = nil; super.close(); back() }
    /// Without coming back to Settings, for when something else opens.
    func drop() { timer?.invalidate(); timer = nil; super.close() }
    override func cancelOperation(_ s: Any?) { close() }
}
