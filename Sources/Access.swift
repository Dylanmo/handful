import AppKit
import ApplicationServices

/// macOS wants the user's OK before Handful may touch another app. Where that OK lives, and how big it is, depends on the version of macOS.
enum Access {
    enum Era: Equatable {
        case classic        // up to macOS 26: Accessibility, one switch for everything
        case device         // macOS 27.0 to 27.2: the same switch, now called Device Control and Data Access
        case perApp         // from macOS 27.3: System & App Protection Override, and an app can ask for one app only
    }
    static func era(_ v: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion) -> Era { v.majorVersion < 27 ? .classic : v.majorVersion == 27 && v.minorVersion < 3 ? .device : .perApp }

    /// New in the macOS 27.3 SDK. Written out, so Handful also builds with an older Xcode.
    private static let target = "AXTrustedCheckOptionTargetBundleIdentifier", allApps = "*"

    /// May Handful work with this app? Never remembered: the user can change it at any time.
    static func may(_ bundle: String?) -> Bool {
        if #available(macOS 27.3, *) { return AXIsProcessTrustedWithOptions([target: bundle ?? allApps] as CFDictionary) }
        return AXIsProcessTrusted()
    }
    static var everywhere: Bool { may(nil) }
    /// Lets macOS ask. From 27.3 only for this one app, not for the whole Mac.
    static func ask(_ bundle: String) {
        var o: [String: Any] = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
        if #available(macOS 27.3, *) { o[target] = bundle }
        _ = AXIsProcessTrustedWithOptions(o as CFDictionary)
    }
    static func page(_ e: Era) -> String { switch e { case .classic: return "Accessibility"; case .device: return "Device Control and Data Access"; case .perApp: return "System & App Protection Override" } }
    static let settings = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility")!

    // MARK: Taking a screenshot itself. Only for that one shortcut, so Handful asks when you use it for the first time, not before.

    static let screenPage = "Screen & System Audio Recording"
    static let screenSettings = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_ScreenCapture")!
    /// A running app may keep an old answer. A fresh copy of Handful that only asks this knows the real one.
    static func mayShoot() -> Bool {
        if CGPreflightScreenCaptureAccess() { return true }
        guard let u = Bundle.main.executableURL else { return false }
        let p = Process(); p.executableURL = u; p.arguments = ["--may-shoot"]; guard (try? p.run()) != nil else { return false }; p.waitUntilExit(); return p.terminationStatus == 0
    }

    static func why(_ e: Era, _ app: ChatApp = .t3) -> String {
        e == .perApp ? "Handful finds the message box in \(app.name) and puts your screenshots in it. macOS wants your OK for that. Handful asks for \(app.name) only, not for your whole Mac."
            : "Handful finds the message box in \(app.name) and puts your screenshots in it. macOS wants your OK for that. This version of macOS has one switch for all apps together; Handful only acts when you add or paste something."
    }
    static func steps(_ e: Era, _ app: ChatApp = .t3) -> [String] {
        switch e {
        case .classic, .device: return ["Click “Ask macOS” and then “Open System Settings”.", "You are now in Privacy & Security, \(page(e)).", "Switch on Handful. If it is not in the list, click + and choose it in Applications."]
        case .perApp: return ["Click “Ask macOS” and allow Handful to control \(app.full).", "Nothing to see? Click “Open settings”. You need Privacy & Security, \(page(e)). The page called Accessibility is a different one.", "Click + and choose Handful. Then click the blue “Choose Apps”, not “Override System Protections”. Choose \(app.full) and set it to “Always”."]
        }
    }
}

/// Shows the right steps for this Mac, and sees by itself when it is done.
final class GuideWindow: NSPanel, NSWindowDelegate {
    private let status = NSTextField(labelWithString: ""), bundle: String, app: ChatApp, may: () -> Bool
    private var timer: Timer?, done: () -> Void
    override var canBecomeKey: Bool { true }

    init(bundle: String, era: Access.Era = Access.era(), version: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion, may: (() -> Bool)? = nil, done: @escaping () -> Void = {}) {
        self.bundle = bundle; app = ChatApp.of(bundle) ?? .t3; self.done = done; self.may = may ?? { Access.may(bundle) }
        super.init(contentRect: NSRect(x: 0, y: 0, width: 460, height: 360), styleMask: [.titled, .closable, .nonactivatingPanel], backing: .buffered, defer: false)
        title = "Handful"; isReleasedWhenClosed = false; level = .floating; collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]; hidesOnDeactivate = false; delegate = self
        func para(_ s: String, _ size: CGFloat = 13, _ w: NSFont.Weight = .regular, _ c: NSColor = Look.ink, width: CGFloat = 412) -> NSTextField { let l = NSTextField(wrappingLabelWithString: ""); l.attributedStringValue = Look.text(s, size, w, c); l.preferredMaxLayoutWidth = width; l.isSelectable = false; return l }
        let steps = NSGridView(views: Access.steps(era, app).enumerated().map { [para("\($0 + 1)", 13, .semibold, Look.ink, width: 14), para($1, 13, .regular, Look.ink, width: 384)] }); steps.rowSpacing = 9; steps.columnSpacing = 10; steps.rowAlignment = .none
        for i in 0..<steps.numberOfRows { steps.row(at: i).yPlacement = .top }
        let ask = NSButton(title: "Ask macOS", target: self, action: #selector(askNow)), open = NSButton(title: "Open settings", target: self, action: #selector(openNow)), later = NSButton(title: "Later", target: self, action: #selector(close))
        for b in [ask, open, later] { b.bezelStyle = .rounded }; ask.keyEquivalent = "\r"
        let v = version, mac = para("This Mac has macOS \(v.majorVersion).\(v.minorVersion)\(v.patchVersion > 0 ? ".\(v.patchVersion)" : "").", 12, .regular, Look.soft)
        let buttons = NSStackView(views: [ask, open, later]); buttons.spacing = 8
        let all = NSStackView(views: [para("Let Handful add screenshots to \(app.name)", 17, .semibold), para(Access.why(era, app), 13, .regular, Look.soft), steps, status, buttons, mac]); all.orientation = .vertical; all.alignment = .leading; all.spacing = 14
        all.edgeInsets = NSEdgeInsets(top: 20, left: 24, bottom: 18, right: 24); all.translatesAutoresizingMaskIntoConstraints = false
        let box = NSView(); box.addSubview(all)
        NSLayoutConstraint.activate([all.topAnchor.constraint(equalTo: box.topAnchor), all.bottomAnchor.constraint(equalTo: box.bottomAnchor), all.leadingAnchor.constraint(equalTo: box.leadingAnchor), all.trailingAnchor.constraint(equalTo: box.trailingAnchor), box.widthAnchor.constraint(equalToConstant: 460)])
        contentView = box; look(); setContentSize(box.fittingSize)
    }
    func show() {
        look(); center(); makeKeyAndOrderFront(nil); timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.look() }
    }
    private(set) var allowed = false
    func look() {
        let was = allowed; allowed = may()
        status.attributedStringValue = Look.text(allowed ? "✓ Done. Press ⌥S in \(app.name)." : "Not allowed yet.", 13, .semibold, allowed ? NSColor.systemGreen : Look.soft)
        if allowed, !was, isVisible { timer?.invalidate(); done(); DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in self?.close() } }
    }
    @objc private func askNow() { Access.ask(bundle) }
    @objc private func openNow() { NSWorkspace.shared.open(Access.settings) }
    func windowWillClose(_ n: Notification) { timer?.invalidate(); timer = nil }
    override func cancelOperation(_ s: Any?) { close() }
}
