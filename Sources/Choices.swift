import AppKit
import Carbon.HIToolbox

/// What you chose in Settings. Read each time it is needed, so a change works at once.
struct Choices {
    /// Where a screenshot goes when you are not in an AI app and you use two or more of them.
    enum Rule: Int, CaseIterable { case last, same, ask }
    private let d: UserDefaults
    init(_ d: UserDefaults) { self.d = d }

    /// Saved is what you turned off, so an AI app that comes on this Mac later is on by itself.
    private var off: [String] { d.stringArray(forKey: "appsOff") ?? [] }
    func isOn(_ c: ChatApp) -> Bool { !off.contains(c.name) }
    func turn(_ c: ChatApp, on: Bool) { d.set(off.filter { $0 != c.name } + (on ? [] : [c.name]), forKey: "appsOff") }

    var rule: Rule { get { Rule(rawValue: d.integer(forKey: "rule")) ?? .last } nonmutating set { d.set(newValue.rawValue, forKey: "rule") } }
    /// For "Always the same".
    var home: String? { get { d.string(forKey: "home") } nonmutating set { d.set(newValue, forKey: "home") } }
    /// You also chat in the browser: there a screenshot is copied and you stay on the page.
    var web: Bool { get { d.bool(forKey: "web") } nonmutating set { d.set(newValue, forKey: "web") } }

    /// The AI apps in the order you used them, last one first. All of them, so an app that is closed can be skipped, also after a restart.
    var used: [String] { d.stringArray(forKey: "usedApps") ?? [] }
    func remember(_ bundle: String) { if used.first != bundle { d.set([bundle] + used.filter { $0 != bundle }, forKey: "usedApps") } }
    func byUse(_ list: [ChatApp]) -> [ChatApp] {
        let u = used; func place(_ c: ChatApp) -> Int { u.firstIndex { c.bundles.contains($0) } ?? .max }
        return list.enumerated().sorted { (place($0.element), $0.offset) < (place($1.element), $1.offset) }.map(\.element)
    }

    var saves: Bool { get { !d.bool(forKey: "skipCopies") } nonmutating set { d.set(!newValue, forKey: "skipCopies") } }
    static let dayChoices = [1, 2, 7]
    var days: Int { get { let n = d.integer(forKey: "days"); return Self.dayChoices.contains(n) ? n : 2 } nonmutating set { d.set(newValue, forKey: "days") } }
    /// "2 days", or "1 day".
    var daysText: String { "\(days) day\(days == 1 ? "" : "s")" }

    // MARK: A permission that was there before

    /// "Allow Until Tomorrow" takes the permission back after a day. Without a word about it Handful would seem broken.
    func had(_ bundle: String) { if !hadBefore(bundle) { d.set((d.stringArray(forKey: "mayBefore") ?? []) + [bundle], forKey: "mayBefore") }; if told(bundle) { d.set((d.stringArray(forKey: "toldGone") ?? []).filter { $0 != bundle }, forKey: "toldGone") } }
    func hadBefore(_ bundle: String) -> Bool { d.stringArray(forKey: "mayBefore")?.contains(bundle) ?? false }
    private func told(_ bundle: String) -> Bool { d.stringArray(forKey: "toldGone")?.contains(bundle) ?? false }
    /// True once: when it was allowed before, and is not any more.
    func tellGone(_ bundle: String) -> Bool { guard hadBefore(bundle), !told(bundle) else { return false }; d.set((d.stringArray(forKey: "toldGone") ?? []) + [bundle], forKey: "toldGone"); return true }
}

/// A shortcut you can set: one of the four, or an empty one for a single app.
enum Slot: Hashable {
    case main(Shortcut), app(Int)       // the place in ChatApp.all
    static var all: [Slot] { Shortcut.allCases.map(Slot.main) + ChatApp.all.indices.map(Slot.app) }
    var id: UInt32 { switch self { case .main(let s): return s.rawValue; case .app(let n): return UInt32(10 + n) } }
    var title: String { switch self { case .main(let s): return s.title; case .app(let n): return "Take screenshot, add to \(ChatApp.all[n].full)" } }
    func combo(_ d: UserDefaults = .standard) -> Combo? {
        switch self { case .main(let s): return s.combo(d); case .app: return (d.array(forKey: "key\(id)") as? [Int]).flatMap { $0.count == 2 ? Combo(key: $0[0], mods: $0[1]) : nil } }
    }
    func save(_ c: Combo?, _ d: UserDefaults = .standard) {
        switch self { case .main(let s): s.save(c, d); case .app: if let c { d.set([c.key, c.mods], forKey: "key\(id)") } else { d.removeObject(forKey: "key\(id)") } }
    }
}

/// Who uses these keys already. macOS lets Handful have most of them anyway, and then the other app loses them.
enum Taken {
    private static let everywhere: [Int: String] = [kVK_ANSI_C: "copy", kVK_ANSI_V: "paste", kVK_ANSI_X: "cut", kVK_ANSI_Z: "undo", kVK_ANSI_A: "select all", kVK_ANSI_Q: "quit", kVK_ANSI_W: "close a window", kVK_ANSI_S: "save", kVK_ANSI_F: "find", kVK_ANSI_N: "open something new", kVK_ANSI_T: "open a tab", kVK_ANSI_P: "print", kVK_ANSI_H: "hide", kVK_ANSI_M: "minimise", kVK_ANSI_Comma: "open settings"]
    /// The AI apps' own shortcuts that work everywhere (read on 31 Dec 2026).
    private static let apps: [(Combo, String)] = [(Combo(key: kVK_Space, mods: optionKey), "ChatGPT"), (Combo(key: kVK_Space, mods: optionKey), "Gemini"), (Combo(key: kVK_ANSI_S, mods: optionKey | cmdKey), "ChatGPT"), (Combo(key: kVK_ANSI_4, mods: controlKey | optionKey | shiftKey), "ChatGPT"), (Combo(key: kVK_ANSI_K, mods: cmdKey), "T3 Code")]
    static func by(_ c: Combo, system: [Combo] = system(), here: (ChatApp) -> Bool = { $0.here() != nil }) -> String? {
        if c.mods == cmdKey, let what = everywhere[c.key] { return "every app, to \(what)" }
        if system.contains(c) || c == Combo(key: kVK_Tab, mods: cmdKey) { return "macOS" }
        let who = apps.filter { a in a.0 == c && ChatApp.all.contains { $0.full == a.1 && here($0) } }.map(\.1)
        return who.isEmpty ? nil : who.joined(separator: " and ")
    }
    /// The Mac's own shortcuts that are turned on: Spotlight, Mission Control, screenshots.
    static func system() -> [Combo] {
        var a: Unmanaged<CFArray>?; guard CopySymbolicHotKeys(&a) == noErr, let list = a?.takeRetainedValue() as? [[String: Any]] else { return [] }
        return list.compactMap { k in
            guard k[kHISymbolicHotKeyEnabled] as? Bool == true, let key = k[kHISymbolicHotKeyCode] as? Int, let m = k[kHISymbolicHotKeyModifiers] as? Int, key != 65535 else { return nil }
            return Combo(key: key, mods: m & (cmdKey | optionKey | controlKey | shiftKey))
        }
    }
}

/// ⌥S types ś on a Polish keyboard. While Handful has that key, the letter is gone in every app.
enum Letters {
    /// The keyboard layout in use, its name, and the language it is for.
    static func layout(_ source: TISInputSource? = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue()) -> (data: Data, name: String, language: String)? {
        guard let source else { return nil }
        func get<T>(_ k: CFString, _ t: T.Type) -> T? { TISGetInputSourceProperty(source, k).map { Unmanaged<AnyObject>.fromOpaque($0).takeUnretainedValue() } as? T }
        guard let d = get(kTISPropertyUnicodeKeyLayoutData, Data.self), let l = get(kTISPropertyInputSourceLanguages, [String].self)?.first else { return nil }
        return (d, get(kTISPropertyLocalizedName, String.self) ?? "", l)
    }
    /// The letter that this key types, when it belongs to the language of the keyboard. The U.S. keyboard types ß with ⌥S, but nobody there needs it.
    static func lost(_ c: Combo, _ k: (data: Data, name: String, language: String)) -> String? {
        guard c.mods & (cmdKey | controlKey) == 0, c.mods & optionKey != 0 else { return nil }
        var dead: UInt32 = 0, n = 0, out = [UniChar](repeating: 0, count: 4)
        k.data.withUnsafeBytes { b in _ = UCKeyTranslate(b.bindMemory(to: UCKeyboardLayout.self).baseAddress!, UInt16(c.key), UInt16(kUCKeyActionDown), UInt32(c.mods >> 8 & 255), UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, 4, &n, &out) }
        guard n > 0 else { return nil }
        let s = String(utf16CodeUnits: out, count: n), own = (Locale(identifier: k.language) as NSLocale).object(forKey: .exemplarCharacterSet) as? CharacterSet
        return s.lowercased().unicodeScalars.allSatisfy { CharacterSet.letters.contains($0) && own?.contains($0) == true } ? s : nil
    }
}
