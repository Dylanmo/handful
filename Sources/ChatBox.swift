import AppKit
import ApplicationServices
import Carbon.HIToolbox

/// Where T3's message box is on the screen, so the strip can grow out of it, and a way to put the cursor in it.
/// T3 shares this only when asked (AXManualAccessibility). Handful reads places and kinds of things, never text.
class ChatBox {
    struct Spot { let box: NSRect; fileprivate let text: AXUIElement; fileprivate var pid: pid_t = 0 }
    private let work = DispatchQueue(label: "handful.chatbox", qos: .userInitiated)
    private var last: Spot?     // only touched on `work`
    private let gate = NSLock(); private var turn = 0
    /// Every new question ends the search that is still running, so adding never waits for it.
    @discardableResult func stop() -> Int { gate.lock(); defer { gate.unlock() }; turn += 1; return turn }
    private func on(_ n: Int) -> Bool { gate.lock(); defer { gate.unlock() }; return n == turn }

    private static func get(_ e: AXUIElement, _ k: String) -> CFTypeRef? { var v: CFTypeRef?; return AXUIElementCopyAttributeValue(e, k as CFString, &v) == .success ? v : nil }
    private static func frame(_ e: AXUIElement) -> CGRect? {
        guard let p = get(e, kAXPositionAttribute), let s = get(e, kAXSizeAttribute) else { return nil }
        var a = CGPoint.zero, b = CGSize.zero; AXValueGetValue(p as! AXValue, .cgPoint, &a); AXValueGetValue(s as! AXValue, .cgSize, &b)
        return b.width > 0 && b.height > 0 ? CGRect(origin: a, size: b) : nil
    }
    private static func root(_ pid: pid_t) -> AXUIElement { let a = AXUIElementCreateApplication(pid); AXUIElementSetMessagingTimeout(a, 1); return a }
    private static func field(_ e: AXUIElement, _ until: Date, _ bundle: String) -> AXUIElement? {
        if Date() > until { return nil }
        if get(e, kAXRoleAttribute) as? String == kAXTextAreaRole { return known(get(e, "AXDOMClassList") as? [String] ?? [], bundle) ? e : nil }
        for c in ((get(e, kAXChildrenAttribute) as? [AXUIElement]) ?? []).reversed() { if let f = field(c, until, bundle) { return f } }
        return nil
    }

    static func known(_ classes: [String], _ bundle: String = App.t3) -> Bool { ChatApp.of(bundle)?.box.map { n in classes.contains { $0.hasPrefix(n) } } ?? false }
    /// T3 may give its message box another name one day. Then the wide text area with the cursor in it will do, but never a terminal.
    static func stands(in role: String?, _ classes: [String], _ size: CGSize) -> Bool { role == kAXTextAreaRole && size.width >= 280 && !classes.contains { $0.contains("xterm") || $0.contains("terminal") } }
    private static func cursor(_ app: AXUIElement) -> AXUIElement? {
        guard let f = get(app, kAXFocusedUIElementAttribute) else { return nil }; let e = f as! AXUIElement
        return stands(in: get(e, kAXRoleAttribute) as? String, get(e, "AXDOMClassList") as? [String] ?? [], frame(e)?.size ?? .zero) ? e : nil
    }

    /// T3 and Claude are built on Electron and share their layout when asked with AXManualAccessibility. ChatGPT is built on OpenAI's own Chromium, which
    /// does not know that word: it wants to be asked the way VoiceOver asks (measured 31 Dec 2026). It answers "not implemented" and shares it anyway.
    static func asks(_ bundle: String) -> [String] { bundle == "com.openai.codex" ? ["AXManualAccessibility", "AXEnhancedUserInterface"] : ["AXManualAccessibility"] }
    private static let loud = "AXEnhancedUserInterface"
    /// The second way tells the app that VoiceOver is on. It costs the app work, and window managers move its window oddly meanwhile. So only around a paste, and off again after that, unless it was on already: then somebody really uses VoiceOver.
    private var lent: [pid_t: Int] = [:]        // only touched on `work`
    private func ask(_ pid: pid_t, _ bundle: String) {
        let a = Self.root(pid)
        for k in Self.asks(bundle) {
            if k == Self.loud { if lent[pid] == nil, Self.get(a, k) as? Bool == true { continue }; let n = (lent[pid] ?? 0) + 1; lent[pid] = n
                work.asyncAfter(deadline: .now() + Self.lending) { if self.lent[pid] == n { self.lent[pid] = nil; AXUIElementSetAttributeValue(a, k as CFString, kCFBooleanFalse) } } }
            AXUIElementSetAttributeValue(a, k as CFString, kCFBooleanTrue)
        }
    }
    static var lending = 30.0
    /// Handful quits inside those 30 seconds: off now, or it stays on until that app starts again.
    func giveBack() { work.sync { for pid in lent.keys { AXUIElementSetAttributeValue(Self.root(pid), Self.loud as CFString, kCFBooleanFalse) }; lent = [:] } }
    /// Asks T3 to share its layout. The first time takes about two seconds, so this runs as soon as T3 comes to the front.
    /// With `soon` a paste is coming: the strip is open. Then also apps that have to be asked the loud way.
    func wake(_ pid: pid_t, _ bundle: String = App.t3, soon: Bool = false) { guard Access.may(bundle), soon || !Self.asks(bundle).contains(Self.loud) else { return }; work.async { self.ask(pid, bundle) } }

    /// The box found before, if it is still there and belongs to this app. Never the box of the chat app you were in before.
    private func kept(_ pid: pid_t) -> Spot? { last.flatMap { $0.pid == pid ? Self.measure($0.text, pid) : nil } }
    private func look(_ pid: pid_t, _ seconds: Double, _ n: Int, _ bundle: String = App.t3) -> Spot? {
        let a = Self.root(pid), start = Date(), end = start.addingTimeInterval(seconds)
        AXUIElementSetAttributeValue(a, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        repeat {
            if let w = Self.get(a, kAXFocusedWindowAttribute) ?? Self.get(a, kAXMainWindowAttribute), let t = Self.field(w as! AXUIElement, end, bundle), let s = Self.measure(t, pid) { last = s; return s }
            if Date().timeIntervalSince(start) > seconds / 2, let t = Self.cursor(a), let s = Self.measure(t, pid) { last = s; return s }
            usleep(60_000)
        } while Date() < end && on(n)
        if on(n) { last = nil }; return nil
    }
    /// The card is the first thing around the text that is clearly wider, with its thin border. T3's own drawers and tabs on top do not count: the strip covers those while it is open.
    static func around(_ text: CGRect, _ parents: [CGRect]) -> CGRect? {
        guard let i = parents.firstIndex(where: { $0.width >= text.width + 24 }) else { return nil }
        let card = parents[i]
        return parents[i...].prefix { abs($0.width - card.width) <= 4 && abs($0.minX - card.minX) <= 4 && abs($0.minY - card.minY) <= 4 }.max { $0.width < $1.width } ?? card
    }
    private static func measure(_ t: AXUIElement, _ pid: pid_t) -> Spot? {
        guard let f = frame(t) else { return nil }
        var up: [CGRect] = [], e = t
        for _ in 0..<10 { guard let p = get(e, kAXParentAttribute) else { break }; e = p as! AXUIElement; guard let r = frame(e) else { break }; up.append(r) }
        return around(f, up).map { Spot(box: flip($0), text: t, pid: pid) }
    }
    /// Accessibility counts from the top of the first screen, windows from the bottom.
    static func flip(_ r: CGRect) -> NSRect { NSRect(x: r.minX, y: (NSScreen.screens.first?.frame.maxY ?? 0) - r.maxY, width: r.width, height: r.height) }

    func find(_ pid: pid_t, _ bundle: String = App.t3, seconds: Double, done: @escaping (Spot?) -> Void) {
        guard Access.may(bundle) else { return done(nil) }
        let n = stop(); work.async { let s = self.look(pid, seconds, n, bundle); DispatchQueue.main.async { done(s) } }
    }
    /// Is the cursor in a message box? If not, and Handful knows what this app calls its box, it puts the cursor there. An app that renames its box only loses that: then you click in it yourself.
    func typing(_ pid: pid_t, _ bundle: String, seconds: Double = 2.5, done: @escaping (Bool) -> Void) {
        guard Access.may(bundle) else { return done(false) }
        let n = stop()
        work.async {
            let slow = Self.asks(bundle).count > 1      // ChatGPT needed just over two seconds the first time
            let a = Self.root(pid), end = Date().addingTimeInterval(slow ? max(seconds, 5) : seconds); var ok = false
            self.ask(pid, bundle)
            let named = ChatApp.of(bundle)?.box != nil, start = Date()
            repeat {
                ok = Self.cursor(a) != nil
                // A short wait first: right after the strip closes the app still has to take the cursor back itself.
                if !ok, named, Date().timeIntervalSince(start) > 0.3, let t = (self.kept(pid) ?? self.look(pid, 0.5, n, bundle))?.text { AXUIElementSetAttributeValue(t, kAXFocusedAttribute as CFString, kCFBooleanTrue); usleep(70_000); ok = Self.cursor(a) != nil }
                if !ok { usleep(80_000) }
            } while !ok && Date() < end && self.on(n)
            DispatchQueue.main.async { done(ok) }
        }
    }
    /// Quick look at the same box again: it moves when T3 opens a panel or a drawer.
    func again(done: @escaping (Spot?) -> Void) { work.async { let s = self.last.flatMap { Self.measure($0.text, $0.pid) }; DispatchQueue.main.async { done(s) } } }
    /// T3 to the front, also from another space or when it is hidden. macOS does not always let one app put another in front, so there is more than one way, one after the other.
    func raise(_ a: NSRunningApplication, done: @escaping (Bool) -> Void) {
        let pid = a.processIdentifier, start = Date()
        let ways: [(String, () -> Void)] = [
            ("activate", { a.unhide(); a.activate() }),
            ("accessibility", { self.work.async { let r = AXUIElementSetAttributeValue(Self.root(pid), kAXFrontmostAttribute as CFString, kCFBooleanTrue); self.trace("frontmost answered \(r.rawValue)") } }),
            ("yield", { NSApp.activate(ignoringOtherApps: true); NSApp.yieldActivation(to: a); a.activate(from: .current, options: []) }),
            ("open", { if let u = a.bundleURL { let c = NSWorkspace.OpenConfiguration(); c.activates = true; NSWorkspace.shared.openApplication(at: u, configuration: c) { _, e in self.trace("open answered \(e.map { "\(($0 as NSError).code)" } ?? "ok")") } } })
        ]
        var held = NSWorkspace.shared.frontmostApplication?.processIdentifier == pid ? 3 : 0      // right after a screenshot the app from before can take the front back, so it has to stay there for a moment
        func look(_ n: Int) {
            let there = NSWorkspace.shared.frontmostApplication?.processIdentifier == pid; held = there ? held + 1 : 0
            if held > 3 { trace("T3 in front after \(Int(Date().timeIntervalSince(start) * 1000)) ms, last tried \(n == 0 ? "nothing" : ways[min((n - 1) / 12, ways.count - 1)].0)"); work.async { Self.unfold(pid) }; return done(true) }
            if n == 80 { trace("T3 never in front"); return done(false) }
            if !there, n % 12 == 0, n / 12 < ways.count { ways[n / 12].1() }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { look(n + 1) }
        }
        look(0)
    }
    /// In the Dock as a small window? Then there is no message box. Only when no other window of T3 is open.
    private static func unfold(_ pid: pid_t) {
        let all = get(root(pid), kAXWindowsAttribute) as? [AXUIElement] ?? []; func small(_ w: AXUIElement) -> Bool { get(w, kAXMinimizedAttribute) as? Bool == true }
        if let w = all.first, all.allSatisfy(small) { AXUIElementSetAttributeValue(w, kAXMinimizedAttribute as CFString, kCFBooleanFalse) }
    }
    /// T3's own search (⌘K): the last chats, every other chat, and a new one in any project.
    func search(_ pid: pid_t, done: @escaping (Bool) -> Void) {
        guard Access.may(App.t3) else { return done(false) }
        let n = stop()
        work.async {
            let a = Self.root(pid)
            // From the message box, because in a terminal ⌘K means something else.
            if let t = (self.kept(pid) ?? self.look(pid, 1.5, n))?.text { AXUIElementSetAttributeValue(t, kAXFocusedAttribute as CFString, kCFBooleanTrue); usleep(70_000) }
            var ok = Self.searching(a)      // already open? A second ⌘K would close it
            if !ok, NSRunningApplication(processIdentifier: pid)?.isActive == true {
                Self.pressCommandK(pid); for _ in 0..<20 where !ok { usleep(50_000); ok = Self.searching(a) }
                self.trace("search open: \(ok)")
            }
            DispatchQueue.main.async { done(ok) }
        }
    }
    /// T3 calls the field in its search plain text (0.1.18). The message box is a text area.
    static func isSearch(_ role: String?) -> Bool { [kAXTextFieldRole, kAXComboBoxRole, kAXStaticTextRole, "AXSearchField"].contains(role) }
    private static func searching(_ a: AXUIElement) -> Bool { get(a, kAXFocusedUIElementAttribute).map { isSearch(get($0 as! AXUIElement, kAXRoleAttribute) as? String) } ?? false }
    /// Only to T3, not to the whole Mac, so the OK for that one app is enough. Once: a second ⌘K closes the search again.
    private static func pressCommandK(_ pid: pid_t) { for d in [true, false] { let e = CGEvent(keyboardEventSource: CGEventSource(stateID: .combinedSessionState), virtualKey: CGKeyCode(kVK_ANSI_K), keyDown: d); e?.flags = .maskCommand; e?.postToPid(pid) } }
    /// Only a demo or a test listens here.
    var trace: (String) -> Void = { _ in }
    /// Work with another app never on the main thread: that app may be slow to answer.
    func paste(into pid: pid_t, done: @escaping (Bool) -> Void) { work.async { let ok = Paster.paste(into: pid); DispatchQueue.main.async { done(ok) } } }
    /// Puts the cursor in the message box, so a paste always lands in the chat. Says no when T3 shows no message box, for example in its settings.
    func focus(_ pid: pid_t, seconds: Double = 1.5, done: @escaping (Bool) -> Void) {
        guard Access.may(App.t3) else { return done(false) }
        let n = stop()
        work.async {
            var ok = false
            if let t = (self.kept(pid) ?? self.look(pid, seconds, n))?.text { ok = true; AXUIElementSetAttributeValue(t, kAXFocusedAttribute as CFString, kCFBooleanTrue); usleep(70_000) }
            DispatchQueue.main.async { done(ok) }
        }
    }
}
