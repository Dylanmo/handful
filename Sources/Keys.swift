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
    /// The same four names in the menu, in Settings and in the README.
    var title: String { switch self { case .open: return "Show screenshots"; case .newest: return "Add new screenshots"; case .shoot: return "Take screenshot, add to chat"; case .choose: return "Take screenshot, choose chat" } }
    func combo(_ d: UserDefaults = .standard) -> Combo { (d.array(forKey: "key\(rawValue)") as? [Int]).flatMap { $0.count == 2 ? Combo(key: $0[0], mods: $0[1]) : nil } ?? normal }
    func save(_ c: Combo?, _ d: UserDefaults = .standard) { if let c, c != normal { d.set([c.key, c.mods], forKey: "key\(rawValue)") } else { d.removeObject(forKey: "key\(rawValue)") } }
}

/// Every key and mouse action in the strip, for Settings, Shortcuts.
enum KeyList {
    static let few: [(String, String)] = [("A S D", "Pick, in your order"), ("↩", "Add what you picked"), ("⇧↩", "Add all new ones"), ("Space", "Look closer, draw boxes"), ("⌘C", "Copy instead"), ("Esc", "Close")]
    static let strip: [(String, String)] = [("A S D F G H J K L", "Pick that one. A is the newest you have not used"), ("⇧ and a letter", "Add that one straight away"), ("↩", "Add what you picked, or the newest"), ("⇧↩", "Add all new ones: from the last half hour, after the last one you used"), ("Space", "Look closer, and close it again"),
        ("←  →", "Move along the row. Hold ⇧ to pick as you go"), ("↑", "Pick the one you are on"), ("⌘A", "Pick the whole group, like the “Pick all” button"), ("⌘C", "Copy instead of add"), ("⌫", "Clear your picks and boxes. Your screenshots stay"), ("⌫ in the large picture", "Remove the last box"), ("⌘,", "Open Settings"), ("Esc or ⌘W", "Close")]
    static let mouse: [(String, String)] = [("Click", "Pick, in the order you click"), ("Double-click", "Add it straight away, with what you already picked"), ("⇧ and click", "Pick everything in between"), ("Drag", "To a chat, a folder or another app"), ("Drag in the large picture", "Draw a box with a number"), ("Right-click", "Keep it, look closer, or show it in Finder")]
}
