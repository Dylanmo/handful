import AppKit
import Carbon.HIToolbox

/// A key with its modifiers, as macOS counts them for shortcuts that work everywhere.
struct Combo: Equatable {
    var key: Int, mods: Int
    static let open = Combo(key: kVK_ANSI_S, mods: optionKey), newest = Combo(key: kVK_ANSI_S, mods: optionKey | shiftKey), shoot = Combo(key: kVK_ANSI_X, mods: optionKey)      // not a letter that picks in the strip: Option may still be down after ⌥S
    static let choose = Combo(key: kVK_ANSI_X, mods: optionKey | shiftKey)

    init(key: Int, mods: Int) { self.key = key; self.mods = mods }
    /// Nil when it has no Command, Option or Control: that would take a normal letter away everywhere.
    init?(_ e: NSEvent) {
        let f = e.modifierFlags; var m = 0
        if f.contains(.command) { m |= cmdKey }; if f.contains(.option) { m |= optionKey }; if f.contains(.control) { m |= controlKey }; if f.contains(.shift) { m |= shiftKey }
        let fkey = Self.names[Int(e.keyCode)]?.hasPrefix("F") ?? false
        guard m & (cmdKey | optionKey | controlKey) != 0 || fkey else { return nil }
        self.init(key: Int(e.keyCode), mods: m)
    }
    var label: String { (mods & controlKey != 0 ? "⌃" : "") + (mods & optionKey != 0 ? "⌥" : "") + (mods & shiftKey != 0 ? "⇧" : "") + (mods & cmdKey != 0 ? "⌘" : "") + Self.name(key) }

    static let names: [Int: String] = [36: "↩", 48: "⇥", 49: "Space", 51: "⌫", 53: "Esc", 76: "⌅", 115: "Home", 116: "Page Up", 117: "⌦", 119: "End", 121: "Page Down", 123: "←", 124: "→", 125: "↓", 126: "↑",
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12", 105: "F13", 107: "F14", 113: "F15", 106: "F16", 64: "F17", 79: "F18", 80: "F19"]
    static func name(_ key: Int) -> String {
        if let n = names[key] { return n }
        guard let src = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(), let p = TISGetInputSourceProperty(src, kTISPropertyUnicodeKeyLayoutData) else { return "?" }
        let data = Unmanaged<CFData>.fromOpaque(p).takeUnretainedValue() as Data; var dead: UInt32 = 0, n = 0, c = [UniChar](repeating: 0, count: 4)
        data.withUnsafeBytes { b in _ = UCKeyTranslate(b.bindMemory(to: UCKeyboardLayout.self).baseAddress!, UInt16(key), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, 4, &n, &c) }
        return n > 0 ? String(utf16CodeUnits: c, count: n).uppercased() : "?"
    }
}

/// The shortcuts that work in every app, also in full screen. They need no permission.
final class HotKeys {
    private var refs: [UInt32: EventHotKeyRef] = [:]
    private static var actions: [UInt32: () -> Void] = [:], ready = false

    init() {
        guard !Self.ready else { return }; Self.ready = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, e, _ in
            var id = EventHotKeyID(); GetEventParameter(e, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            let n = id.id; DispatchQueue.main.async { HotKeys.actions[n]?() }; return noErr
        }, 1, &spec, nil, nil)
    }
    @discardableResult
    func set(_ id: UInt32, _ c: Combo, action: @escaping () -> Void) -> Bool {
        drop(id); var r: EventHotKeyRef?
        guard RegisterEventHotKey(UInt32(c.key), UInt32(c.mods), EventHotKeyID(signature: 0x484E4446, id: id), GetApplicationEventTarget(), 0, &r) == noErr, let r else { return false }
        refs[id] = r; Self.actions[id] = action; return true
    }
    func drop(_ id: UInt32) { if let r = refs.removeValue(forKey: id) { UnregisterEventHotKey(r) }; Self.actions[id] = nil }
}

/// Remembers the shortcuts you can change.
enum Shortcut: UInt32, CaseIterable {
    case open = 1, newest = 2, shoot = 3, choose = 4
    var normal: Combo { switch self { case .open: return .open; case .newest: return .newest; case .shoot: return .shoot; case .choose: return .choose } }
    /// The same four names in the menu, this window and the README.
    var title: String { switch self { case .open: return "Show screenshots"; case .newest: return "Add new screenshots"; case .shoot: return "Take screenshot, add to chat"; case .choose: return "Take screenshot, choose chat" } }
    var more: String { switch self { case .open: return "Press again to close"; case .newest: return "In T3 Code only the newest, elsewhere all new ones"; case .shoot: return "Goes to the chat you had open in T3 Code"; case .choose: return "Choose a chat in T3 Code, then press ⌘V" } }
    func combo(_ d: UserDefaults = .standard) -> Combo { (d.array(forKey: "key\(rawValue)") as? [Int]).flatMap { $0.count == 2 ? Combo(key: $0[0], mods: $0[1]) : nil } ?? normal }
    func save(_ c: Combo?, _ d: UserDefaults = .standard) { if let c, c != normal { d.set([c.key, c.mods], forKey: "key\(rawValue)") } else { d.removeObject(forKey: "key\(rawValue)") } }
}

/// One window that lists every key, and where the ones that work everywhere can be changed.
final class KeysWindow: NSPanel, NSWindowDelegate {
    private let changed: (Shortcut, Combo?) -> Bool, pause: (Bool) -> Void
    private var monitor: Any?, buttons: [Shortcut: NSButton] = [:], recording: Shortcut?
    private let note = NSTextField(wrappingLabelWithString: "")
    override var canBecomeKey: Bool { true }

    static let inStrip: [(String, String)] = [("A S D F G H J K L", "Pick that one. A is the newest you have not used"), ("⇧ and a letter", "Add that one straight away"), ("↩", "Add what you picked, or the newest"), ("⇧↩", "Add all new ones: from the last half hour, after the last one you used"), ("Space", "Look closer, and close it again"),
        ("←  →", "Move along the row. Hold ⇧ to pick as you go"), ("↑", "Pick the one you are on"), ("⌘A", "Pick the whole group, like the “Pick all” button"), ("⌘C", "Copy instead of add"), ("⌫", "Clear your picks and boxes. Your screenshots stay"), ("⌫ in the large picture", "Remove the last box"), ("Esc or ⌘W", "Close")]
    static let mouse: [(String, String)] = [("Click", "Pick, in the order you click"), ("Double-click", "Add it straight away, with what you already picked"), ("⇧ and click", "Pick everything in between"), ("Drag", "To a chat, a folder or another app"), ("Drag in the large picture", "Draw a box with a number"), ("Right-click", "Keep it, look closer, or show it in Finder")]

    init(changed: @escaping (Shortcut, Combo?) -> Bool, pause: @escaping (Bool) -> Void) {
        self.changed = changed; self.pause = pause
        super.init(contentRect: NSRect(x: 0, y: 0, width: 550, height: 600), styleMask: [.titled, .closable, .nonactivatingPanel], backing: .buffered, defer: false)
        title = "Keyboard Shortcuts"; isReleasedWhenClosed = false; level = .floating; collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]; hidesOnDeactivate = false; delegate = self
        var rows: [[NSView]] = [], heads: [Int] = []
        func head(_ s: String) { heads.append(rows.count); rows.append([NSTextField(labelWithAttributedString: Look.text(s, 13, .semibold)), NSGridCell.emptyContentView]) }
        func line(_ k: String, _ s: String) { let l = NSTextField(labelWithAttributedString: Look.text(k, 13, .medium)); rows.append([l, NSTextField(labelWithAttributedString: Look.text(s, 13, .regular, Look.soft))]) }
        head("In every app")
        for s in Shortcut.allCases {
            let b = NSButton(title: s.combo().label, target: self, action: #selector(record(_:))); b.tag = Int(s.rawValue); b.bezelStyle = .rounded; b.setAccessibilityLabel("\(s.title), \(s.combo().label). Click to change")
            b.widthAnchor.constraint(greaterThanOrEqualToConstant: 96).isActive = true; buttons[s] = b
            let two = NSStackView(views: [NSTextField(labelWithAttributedString: Look.text(s.title, 13, .medium)), NSTextField(labelWithAttributedString: Look.text(s.more, 12, .regular, Look.soft))]); two.orientation = .vertical; two.alignment = .leading; two.spacing = 1
            rows.append([b, two])
        }
        note.font = .systemFont(ofSize: 12); note.textColor = Look.soft; note.preferredMaxLayoutWidth = 500; let reset = NSButton(title: "Restore Defaults", target: self, action: #selector(normal)); reset.bezelStyle = .rounded
        let noteRow = rows.count; rows.append([note, NSGridCell.emptyContentView])
        head("While your screenshots are open"); Self.inStrip.forEach(line); head("With the mouse"); Self.mouse.forEach(line)
        let g = NSGridView(views: rows); g.rowSpacing = 7; g.columnSpacing = 18; g.rowAlignment = .none; g.column(at: 0).xPlacement = .leading; g.column(at: 0).width = 166
        for i in 0..<g.numberOfRows { g.row(at: i).yPlacement = .center }
        for h in heads { g.mergeCells(inHorizontalRange: NSRange(location: 0, length: 2), verticalRange: NSRange(location: h, length: 1)); if h > 0 { g.row(at: h).topPadding = 12 } }
        g.mergeCells(inHorizontalRange: NSRange(location: 0, length: 2), verticalRange: NSRange(location: noteRow, length: 1))
        let v = NSView(); for x in [g, reset] { x.translatesAutoresizingMaskIntoConstraints = false; v.addSubview(x) }
        NSLayoutConstraint.activate([g.topAnchor.constraint(equalTo: v.topAnchor, constant: 18), g.leadingAnchor.constraint(equalTo: v.leadingAnchor, constant: 24), g.trailingAnchor.constraint(lessThanOrEqualTo: v.trailingAnchor, constant: -24),
            reset.topAnchor.constraint(equalTo: g.bottomAnchor, constant: 16), reset.leadingAnchor.constraint(equalTo: g.leadingAnchor), reset.bottomAnchor.constraint(equalTo: v.bottomAnchor, constant: -18), v.widthAnchor.constraint(equalToConstant: 550)])
        contentView = v; say(); setContentSize(v.fittingSize)
    }
    private func say(_ s: String = "Click a shortcut to change it, then press the new keys.") { note.stringValue = s }

    @objc private func record(_ b: NSButton) {
        guard let s = Shortcut(rawValue: UInt32(b.tag)) else { return }
        stop(); recording = s; b.title = "Press keys…"; say("Press the new keys. Esc keeps the old ones."); pause(true)
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in self?.take(e); return nil }
    }
    func take(_ e: NSEvent) {
        guard let s = recording else { return }
        if e.keyCode == 53 { stop(); say(); return }
        guard let c = Combo(e) else { say("Use it together with ⌘, ⌥ or ⌃."); return }
        if Shortcut.allCases.contains(where: { $0 != s && $0.combo() == c }) { say("\(c.label) is already used above. Press other keys."); return }
        stop(); say(changed(s, c) ? "\(c.label) works from now on." : "\(c.label) is taken by macOS or another app. The old one stays."); titles()
    }
    private func stop() { if let m = monitor { NSEvent.removeMonitor(m); monitor = nil }; if recording != nil { recording = nil; pause(false) }; titles() }
    private func titles() { for (s, b) in buttons { b.title = s.combo().label } }
    @objc private func normal() { stop(); let ok = Shortcut.allCases.map { changed($0, nil) }; titles(); say(ok.allSatisfy { $0 } ? "Back to ⌥S, ⌥⇧S, ⌥X and ⌥⇧X." : "One of them is taken by another app.") }
    func windowWillClose(_ n: Notification) { stop(); say() }
    override func cancelOperation(_ s: Any?) { close() }
}
