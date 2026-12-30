import AppKit
import ApplicationServices
import Carbon.HIToolbox
import CoreAudio
import ImageIO
import UniformTypeIdentifiers

// Tests a test copy of Handful in the real app of another chat: any.sh <claude|chatgpt|gemini> <folder>. Read the rules in any.sh first.
// It only looks inside the message box and the card around it. Never at chats, the sidebar or titles, and it never prints them.
setbuf(stdout, nil)
var bad = 0
func ok(_ n: String, _ c: Bool, _ more: String = "") { print((c ? "PASS " : "FAIL ") + n + (more.isEmpty ? "" : "  [\(more)]")); if !c { bad += 1 } }
func spin(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
func until(_ s: Double, _ c: () -> Bool) -> Double? { let t = Date(); while Date().timeIntervalSince(t) < s { if c() { return Date().timeIntervalSince(t) }; spin(0.04) }; return nil }
func ms(_ t: Double?) -> String { t.map { "\(Int($0 * 1000)) ms" } ?? "never" }

/// The same check as in the test for T3: no key and no click while a microphone is in use. Esc cancelled two of the user's dictations once.
func micBusy() -> Bool {
    func ask<T>(_ id: AudioObjectID, _ sel: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope, _ empty: T) -> [T] {
        var a = AudioObjectPropertyAddress(mSelector: sel, mScope: scope, mElement: kAudioObjectPropertyElementMain), size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &a, 0, nil, &size) == noErr, size > 0 else { return [] }
        var v = [T](repeating: empty, count: Int(size) / MemoryLayout<T>.size); return AudioObjectGetPropertyData(id, &a, 0, nil, &size, &v) == noErr ? v : [] }
    func inputs(_ id: AudioObjectID) -> UInt32 { var a = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams, mScope: kAudioObjectPropertyScopeInput, mElement: kAudioObjectPropertyElementMain), n: UInt32 = 0; AudioObjectGetPropertyDataSize(id, &a, 0, nil, &n); return n }
    return ask(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDevices, kAudioObjectPropertyScopeGlobal, AudioObjectID(0)).contains { inputs($0) > 0 && (ask($0, kAudioDevicePropertyDeviceIsRunningSomewhere, kAudioObjectPropertyScopeGlobal, UInt32(0)).first ?? 0) != 0 }
}
if CommandLine.arguments.contains("--mic") { exit(micBusy() ? 1 : 0) }
if micBusy() { print("a microphone is in use, nothing tested"); exit(3) }

/// What is different per app. Each app has a chat of its own that fills this in.
struct Target {
    let app: ChatApp
    var newChat: (Int, CGEventFlags) = (kVK_ANSI_N, .maskCommand)
    /// Is this part of the card one attached picture? Role, description or title, classes.
    var isPicture: (String, String, [String]) -> Bool = { r, d, _ in r == kAXButtonRole && d.lowercased().hasPrefix("remove") }
}
let targets = ["claude": Target(app: ChatApp.all[1], isPicture: { r, d, _ in r == kAXButtonRole && d.lowercased().contains("remove") }), "chatgpt": Target(app: ChatApp.all[2]), "gemini": Target(app: ChatApp.all[3])]

let args = CommandLine.arguments
guard args.count > 3, let to = targets[args[1]], let bundle = to.app.here() else { print("this app is not on this Mac, nothing tested"); exit(3) }
let out = args[2], copy = args[3], steps = args.dropFirst(4), fm = FileManager.default
guard Access.may(bundle) else { print("no permission for this test tool, nothing tested"); exit(3) }
let tmp = fm.temporaryDirectory.appendingPathComponent("handful-any-\(getpid())"), saved = tmp.appendingPathComponent("saved"); try! fm.createDirectory(at: saved, withIntermediateDirectories: true)
let tag = "handful-check", now = Date(), sizes = [(1120, 600), (390, 780), (1280, 800), (900, 500)]
for (i, v) in sizes.enumerated() { _ = SelfTest.file(saved, "\(tag)-\(i + 1).png", SelfTest.picture(v.0, v.1, hue: CGFloat(i) / 4, text: "\(i + 1)"), age: Double(i) * 40 + 20, from: now) }

let before = NSWorkspace.shared.frontmostApplication, had = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first, clip = Paster.snapshot(), mouse = NSEvent.mouseLocation, top = NSScreen.screens[0].frame.maxY
var chat: NSRunningApplication!, pid: pid_t = 0, lastWords: () -> Void = {}
func inFront() -> Bool { NSWorkspace.shared.frontmostApplication?.processIdentifier == chat?.processIdentifier }
func finish() -> Never {
    let last = lastWords; lastWords = {}; last()
    if pid != 0 { kill(pid, SIGTERM) }; Paster.restore(clip); CGWarpMouseCursorPosition(CGPoint(x: mouse.x, y: top - mouse.y))
    if had == nil { chat?.terminate() }; before?.activate()       // opened by this test: closed again. Never one that was already open
    print((try? String(contentsOf: tmp.appendingPathComponent("said.txt"), encoding: .utf8)) ?? "Handful said nothing"); try? fm.removeItem(at: tmp)
    print(bad == 0 ? "ALL PASS" : "\(bad) FAILED"); exit(bad == 0 ? 0 : 1)
}
func calm() { if micBusy() { print("a microphone came on, stopped here"); bad += 1; finish() } }
/// Keys only while the right app is in front. Return is not in here on purpose: nothing may be sent.
func key(_ c: Int, _ f: CGEventFlags = []) { guard c != kVK_Return, c != kVK_ANSI_KeypadEnter else { fatalError("never Return") }; calm(); guard inFront() else { print("      \(to.app.name) is not in front, key left out"); bad += 1; return }
    for d in [true, false] { let e = CGEvent(keyboardEventSource: CGEventSource(stateID: .combinedSessionState), virtualKey: CGKeyCode(c), keyDown: d); e?.flags = f; e?.post(tap: .cghidEventTap) } }

// MARK: Claude desktop app. Only its normal chat: a new one is opened with the app's own link, never ⌘N, which can also start a Code or Cowork session.

/// The web pages inside the app's windows, and the text boxes in one. Only kinds, sizes and the start of an address are read.
func every(_ from: AXUIElement, _ roles: [String]) -> [AXUIElement] { var found: [AXUIElement] = [], n = 0
    func walk(_ e: AXUIElement, _ d: Int) { n += 1; if n > 6000 || d > 45 { return }; if roles.contains(get(e, kAXRoleAttribute) as? String ?? "") { found.append(e) }; for c in (get(e, kAXChildrenAttribute) as? [AXUIElement]) ?? [] { walk(c, d + 1) } }
    walk(from, 0); return found }
func pages() -> [AXUIElement] { ((get(root, kAXWindowsAttribute) as? [AXUIElement]) ?? []).flatMap { every($0, ["AXWebArea"]) } }
func address(_ e: AXUIElement) -> String { guard let u = get(e, "AXURL") as? URL else { return "no address" }; return "\(u.scheme ?? "")://\(u.host ?? "")/\(u.pathComponents.dropFirst().first ?? "")" }
/// Wait until the app has loaded its page before the link is sent: a link to an app that is still starting can get lost.
func claudeNewChat() {
    calm(); var answer = AXError.success      // asked again and again: an app that is still starting does not hear it
    let t = until(30) { answer = AXUIElementSetAttributeValue(root, "AXManualAccessibility" as CFString, kCFBooleanTrue); spin(0.4); return box() != nil || pages().contains { (get($0, "AXURL") as? URL)?.host == "claude.ai" } }
    print("      the app's page is there after \(ms(t)); asking it to share its layout answered \(answer.rawValue)"); spin(1.5)
    calm(); NSWorkspace.shared.open(URL(string: to.app.fresh!)!); spin(1.5)      // the same link Handful itself uses
}
/// No message box with the cursor: say what is there. A box without the cursor gets it, the way Handful does it in T3.
func claudeFocus() -> Bool {
    for w in (get(root, kAXWindowsAttribute) as? [AXUIElement]) ?? [] { var kinds: [String: Int] = [:]; for r in [kAXGroupRole, "AXScrollArea", "AXWebArea", kAXButtonRole, "AXUnknown", kAXToolbarRole] { kinds[r] = every(w, [r]).count }; print("      a window \(Int(frame(w).width))x\(Int(frame(w).height)) holds \(kinds.filter { $0.value > 0 })") }
    let ps = pages(); print("      windows: \(((get(root, kAXWindowsAttribute) as? [AXUIElement]) ?? []).count), pages: \(ps.map(address))")
    let cur = get(root, kAXFocusedUIElementAttribute).map { $0 as! AXUIElement }; print("      the cursor is in: \(cur.flatMap { get($0, kAXRoleAttribute) as? String } ?? "nothing") \(cur.map { "\(Int(frame($0).width))x\(Int(frame($0).height))" } ?? "")")
    for p in ps { let boxes = every(p, [kAXTextAreaRole, kAXTextFieldRole]); print("      \(address(p)): text boxes \(boxes.map { "\(get($0, kAXRoleAttribute) as? String ?? "?") \(Int(frame($0).width))x\(Int(frame($0).height))" })")
        if (get(p, "AXURL") as? URL)?.path == "/new", let b = boxes.first(where: { frame($0).width >= 280 }) { calm(); AXUIElementSetAttributeValue(b, kAXFocusedAttribute as CFString, kCFBooleanTrue); spin(0.6); print("      NOTE: the link opened the new chat WITHOUT the cursor in the box. After putting it there: \(box() == nil ? "still not" : "it is there")"); return box() != nil } }
    return false
}
/// The page around the message box. Its address says which part of the app this is. Only the start of a path is ever printed.
func page() -> AXUIElement? { guard var e = box() else { return nil }; for _ in 0..<60 { if get(e, kAXRoleAttribute) as? String == "AXWebArea" { return e }; guard let p = get(e, kAXParentAttribute) else { break }; e = p as! AXUIElement }; return nil }
func claudeOnlyChat() {
    let u = page().flatMap { get($0, "AXURL") as? URL }, shape = u.map { "\($0.scheme ?? "")://\($0.host ?? "")/\($0.pathComponents.dropFirst().first ?? "")" } ?? "no address"
    ok("Claude: this is the page of a new normal chat", u?.path == "/new", shape)
    if u?.path != "/new" { print("      another part of the app, so nothing is tried"); finish() }
}
/// Like card(), but Claude's card grows with many pictures, and anything much wider than the box is not the card.
func claudeCard() -> AXUIElement? { guard var e = box() else { return nil }; let w = frame(e).width; for _ in 0..<12 { guard let p = get(e, kAXParentAttribute) else { break }; let q = p as! AXUIElement, f = frame(q); if f.height > 520 || f.width > w + 90 { break }; e = q }; return e }
func claudeWalk(_ see: (AXUIElement, String, String, [String], Int) -> Void) { guard let c = claudeCard() else { return }; var n = 0
    func walk(_ e: AXUIElement, _ d: Int) { n += 1; if n > 2500 { return }; let r = get(e, kAXRoleAttribute) as? String ?? "?", t = [kAXDescriptionAttribute, kAXTitleAttribute].compactMap { get(e, $0) as? String }.first { !$0.isEmpty } ?? ""
        see(e, r, t, get(e, "AXDOMClassList") as? [String] ?? [], d); if e != box() { for k in (get(e, kAXChildrenAttribute) as? [AXUIElement]) ?? [] { walk(k, d + 1) } } }
    walk(c, 0) }
func chips() -> [(AXUIElement, String)] { var a: [(AXUIElement, String)] = []; claudeWalk { e, r, t, c, _ in if to.isPicture(r, t, c) { a.append((e, t)) } }; return a }
/// What the card is made of. No text that is written on the screen, only names of buttons and pictures.
func cprobe(_ n: String) { print("--- card, \(n)"); claudeWalk { e, r, t, c, d in print(String(repeating: "  ", count: min(d, 14)) + "\(r) \([kAXButtonRole, kAXImageRole, "AXGroup"].contains(r) ? String(t.prefix(50)) : t.isEmpty ? "" : "(\(t.count) characters)") .\(c.prefix(3).joined(separator: ".")) \(Int(frame(e).width))x\(Int(frame(e).height))") } }
/// Pictures of the message box only: the text and what is attached, nothing around it.
func cshot(_ n: String) { guard let b = box() else { return }; let f = chips().reduce(frame(b)) { $0.union(frame($1.0)) }.insetBy(dx: -28, dy: -28), p = Process(); p.launchPath = "/usr/sbin/screencapture"; p.arguments = ["-x", "-R", "\(Int(f.minX)),\(Int(f.minY)),\(Int(f.width)),\(Int(f.height))", "\(out)/\(n).png"]; try? p.run(); p.waitUntilExit() }
/// Error words of the app, from the places it marks as an alert. Only short ones about files and pictures.
func alerts() -> [String] { guard let w = page() else { return [] }; var found: [String] = [], n = 0
    func words(_ e: AXUIElement, _ d: Int) { for k in [kAXValueAttribute, kAXDescriptionAttribute, kAXTitleAttribute] { if let s = get(e, k) as? String, s.count < 200, s.range(of: "(?i)file|image|picture|upload|large|size|pixel|maximum|limit|support|too |only", options: .regularExpression) != nil, !found.contains(s) { found.append(s) } }; if d < 6 { for c in (get(e, kAXChildrenAttribute) as? [AXUIElement]) ?? [] { words(c, d + 1) } } }
    func walk(_ e: AXUIElement) { n += 1; if n > 4000 { return }; let sub = get(e, kAXSubroleAttribute) as? String ?? ""; if sub.hasPrefix("AXApplicationAlert") || sub == "AXApplicationStatus" { words(e, 0); return }; for c in (get(e, kAXChildrenAttribute) as? [AXUIElement]) ?? [] { walk(c) } }
    walk(w); return found }
func ctidy() -> Bool { for _ in 0..<60 { guard let r = chips().first else { break }; AXUIElementPerformAction(r.0, kAXPressAction as CFString); spin(0.25) }; return until(3) { chips().isEmpty } != nil }
/// Somebody moved the mouse: they are back. Stop and give the screen back.
func someone() { if CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .mouseMoved) < 4 { print("the mouse moved, so somebody is back: stopped here"); bad += 1; finish() }; calm() }

func put(_ letters: [Int], command: Bool = false) -> Int? {
    NSPasteboard.general.clearContents(); key(kVK_ANSI_S, .maskAlternate); guard until(3, { strip() != nil }) != nil else { ok("⌥S opens the strip", false); return nil }; spin(0.5)
    if command { key(kVK_ANSI_A, .maskCommand); spin(0.3) } else { for l in letters { key(l); spin(0.15) } }
    key(kVK_ANSI_C, .maskCommand); _ = until(8) { files() > 0 && strip() == nil }; spin(0.3); return files()
}
/// ⌘V, then wait until the number stands still.
func pasteAndCount(_ want: Int, _ seconds: Double = 20) -> (got: Int, first: Double?, all: Double?) {
    let t = Date(); key(kVK_ANSI_V, .maskCommand); var first: Double?, all: Double?, last = -1, since = Date()
    while Date().timeIntervalSince(t) < seconds { let n = chips().count; if n > 0, first == nil { first = Date().timeIntervalSince(t) }; if n >= want, all == nil { all = Date().timeIntervalSince(t) }; if n != last { last = n; since = Date() }; if (all != nil && Date().timeIntervalSince(since) > 1.5) || (first != nil && Date().timeIntervalSince(since) > 5) { break }; spin(0.15) }
    return (chips().count, first, all)
}
func order() -> String { let names = chips().compactMap { c -> Int? in c.1.range(of: "handful-check-[0-9]+", options: .regularExpression).flatMap { Int(c.1[$0].dropFirst(14)) } }; return names.count == chips().count && !names.isEmpty ? (names == names.sorted() ? "in the picked order" : "order \(names)") : "order: see the picture" }
/// n samples, the oldest is number 1 and is picked first by ⌘A.
func samples(_ n: Int) { for u in (try? fm.contentsOfDirectory(at: saved, includingPropertiesForKeys: nil)) ?? [] { try? fm.removeItem(at: u) }; for k in 1...n { _ = SelfTest.file(saved, String(format: "\(tag)-%02d.png", k), SelfTest.picture(640 + k, 420, hue: CGFloat(k % 10) / 10, text: "\(k)"), age: Double(n - k) * 3 + 8, from: Date()) } }

// The text in the box. Only ever compared with what this test put there itself, never printed.
let words = "handful check, made up words"
func boxText() -> String { (box().flatMap { get($0, kAXValueAttribute) as? String } ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
func onlyOurs() -> Bool { let t = boxText(); return !t.isEmpty && t.replacingOccurrences(of: words, with: "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
func wipe() { if onlyOurs() { key(kVK_ANSI_A, .maskCommand); spin(0.2); key(kVK_Delete); spin(0.6) } }
/// What an earlier run of this test may have left behind, and nothing else: its own words, and pictures with its own name.
func leftovers() { if box() == nil { return }; if onlyOurs() { print("      the made-up text of an earlier run is still in the box: taken out"); wipe() }
    for _ in 0..<30 { guard let r = chips().first(where: { $0.1.contains(tag) }) else { break }; print("      a sample of an earlier run: taken out"); AXUIElementPerformAction(r.0, kAXPressAction as CFString); spin(0.4) } }
func state() -> String { if box() == nil { return "no message box" }; let t = boxText(), n = chips().count; return (t.isEmpty ? "no text" : t == words ? "the made-up text" : "\(t.count) characters") + " and \(n) picture\(n == 1 ? "" : "s")" }
func openLink(_ link: String) -> Double? { calm(); let t = Date(); NSWorkspace.shared.open(URL(string: link)!); spin(0.3); return until(12) { inFront() && box() != nil }.map { _ in Date().timeIntervalSince(t) } }

/// What the app's own link to a new chat does, for ⌥⇧X.
func link() {
    let fresh = to.app.fresh!
    someone(); guard empty() else { return }
    NSPasteboard.general.clearContents(); NSPasteboard.general.setString(words, forType: .string); key(kVK_ANSI_V, .maskCommand); _ = until(3) { boxText() == words }
    guard boxText() == words else { ok("link: made-up text goes into the box", false, state()); return }
    var t = openLink(fresh); spin(1); print("      link, on a new chat with text in the box: cursor in the box after \(ms(t)); the box then has \(state())")
    if boxText() != words { wipe(); NSPasteboard.general.clearContents(); NSPasteboard.general.setString(words, forType: .string); key(kVK_ANSI_V, .maskCommand); spin(1) }

    // Away to another page and back with the link: is the half-typed text still there?
    calm(); NSWorkspace.shared.open(URL(string: "claude://claude.ai/settings")!); spin(3); print("      link to the settings page: \(box() == nil ? "left the chat" : "a message box still has the cursor")")
    t = openLink(fresh); spin(1.5); ok("link: from another page it opens a new chat with the cursor in the box", t != nil && page().flatMap { get($0, "AXURL") as? URL }?.path == "/new", ms(t))
    if t == nil, !claudeFocus() { claudeNewChat(); if box() == nil, !claudeFocus() { print("      no way back to the box, the link tests stop here"); return } }
    print("      back from the other page the box has \(state())")
    wipe(); ok("link: the made-up text is taken out again", box() != nil && boxText().isEmpty, state()); if !empty() { return }

    // A picture that was not sent yet, then the link again: the second ⌥⇧X in a row
    someone(); guard let n = put([kVK_ANSI_A]), n == 1 else { return }; _ = pasteAndCount(1); spin(2)
    t = openLink(fresh); spin(1.5); print("      link, with 1 picture not sent yet: cursor after \(ms(t)); the box then has \(state())"); _ = ctidy()
    calm(); NSWorkspace.shared.open(URL(string: "claude://claude.ai/settings")!); spin(3); _ = openLink(fresh); spin(2); if box() == nil { _ = claudeFocus() }; print("      and after another page and back: \(state())"); if !ctidy() { return }

    // From another app, which is where ⌥⇧X is pressed
    if let other = before, other.bundleIdentifier != bundle { someone(); other.activate(); _ = until(5) { !inFront() }; spin(1)
        t = openLink(fresh); spin(1); ok("link: from another app Claude comes to the front with the cursor in an empty box", t != nil && inFront() && boxText().isEmpty, "\(ms(t)), \(state())") }
}

/// Claude closed, then the link. Only when this test opened Claude itself.
func cold() {
    guard had == nil, chips().isEmpty else { return }
    someone(); let old = chat.processIdentifier; chat.terminate(); guard until(20, { chat.isTerminated }) != nil else { print("      Claude did not quit, so the cold start is not tried"); return }; spin(2)
    let t = Date(); NSWorkspace.shared.open(URL(string: to.app.fresh!)!)
    let up = until(45) { if let a = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first(where: { !$0.isTerminated && $0.processIdentifier != old }) { if a.processIdentifier != chat.processIdentifier { chat = a; root = AXUIElementCreateApplication(a.processIdentifier); AXUIElementSetMessagingTimeout(root, 2) }; AXUIElementSetAttributeValue(root, "AXManualAccessibility" as CFString, kCFBooleanTrue) }; return chat.processIdentifier != old && inFront() && box() != nil }
    let s = Date().timeIntervalSince(t); spin(3); print("      link with Claude closed: \(up == nil ? "no message box with the cursor within 45 s" : "cursor in the box after \(ms(s))"); after 3 s more the box has \(state()), \(box() == nil ? "no cursor" : "cursor still there")")
}

func claude() {
    lastWords = { if pid != 0, inFront() { wipe() }; if pid != 0, inFront(), !chips().isEmpty, !ctidy() { print("      NOTE: made-up samples are still in the draft of a new chat") } }
    if steps.contains("probe") { cprobe("empty") }
    let start = chips().count; if start > 0 { print("      there is already a remove button in an empty card: \(chips().map(\.1)). Nothing tried"); bad += 1; finish() }

    // Question 1 and 4: one picture, and where the strip stands
    NSPasteboard.general.clearContents(); key(kVK_ANSI_S, .maskAlternate); let s = until(3) { strip() != nil }; ok("⌥S opens the strip over Claude", s != nil, ms(s)); if s == nil { return }; spin(0.5)
    if let f = strip(), let c = claudeCard().map(frame), let w = page().map(frame) { print("      window \(Int(w.width))x\(Int(w.height)); strip \(Int(f.width))x\(Int(f.height)) at \(Int(f.minX)),\(Int(f.minY)); card \(Int(c.width))x\(Int(c.height)) at \(Int(c.minX)),\(Int(c.minY)); \(f.intersects(c) ? "the strip covers part of the card" : "beside each other, \(Int(f.minY - c.maxY)) px below it")") }
    ok("Claude stays in front with the strip open", inFront()); key(kVK_ANSI_A); spin(0.2); key(kVK_ANSI_C, .maskCommand); let k = until(4) { files() == 1 && strip() == nil }; ok("one copied, strip closed", k != nil, ms(k)); ok("the cursor is still in the message box", until(3, { box() != nil }) != nil)
    let one = pasteAndCount(1); ok("⌘V puts 1 picture in the message box", one.got == 1, "\(one.got), \(ms(one.first))")
    if steps.contains("probe") || one.got != 1 { cprobe("one picture") }
    cshot("one")
    if !ctidy() || one.got == 0 { print("      the remove button is not known yet. Stopped here, so nothing piles up"); bad += 1; return }
    ok("taken out again", empty()); if !empty() { return }
    // The same long page through Handful: in parts
    someone(); for u in (try? fm.contentsOfDirectory(at: saved, includingPropertiesForKeys: nil)) ?? [] { try? fm.removeItem(at: u) }; _ = SelfTest.file(saved, "\(tag)-01.png", SelfTest.picture(900, 30000, text: "page"), age: 20, from: Date())
    if let f = put([kVK_ANSI_A]) { ok("the long page: Handful copies 13 parts", f == 13, "\(f)"); let r = pasteAndCount(f, 30); ok("the long page: all parts arrive", r.got == f, "\(r.got), all after \(ms(r.all))"); cshot("parts"); if !ctidy() { return } }

    link(); if box() == nil || !empty() { print("      after the link tests, back to a clean new chat"); claudeNewChat(); if box() == nil { _ = claudeFocus() }; leftovers() }
    guard empty() else { print("      the box is not empty (\(state())), stopped"); bad += 1; return }

    // Question 2: three, ten, twenty, one more than the limit
    for n in [3, 10, 20, 21] {
        someone(); samples(n); guard let f = put([], command: true) else { return }; ok("\(n): Handful copies them all", f == n, "\(f)")
        let r = pasteAndCount(min(n, 20), 30); ok("\(n): \(min(n, 20)) arrive", r.got == min(n, 20), "\(r.got) in the box, first after \(ms(r.first)), all after \(ms(r.all)); \(order())"); let a = alerts(); if !a.isEmpty { print("      Claude says: \(a)") }
        if n == 3 || n == 21 { cshot("\(n)") }; if !ctidy() { print("      not all came out again, stopped"); bad += 1; return }; spin(0.5)
    }

    // Question 3: kinds, the files as they are (without Handful making them smaller)
    let kinds = tmp.appendingPathComponent("kinds"); try? fm.createDirectory(at: kinds, withIntermediateDirectories: true)
    let plain = SelfTest.picture(1200, 800, text: "kind")
    func write(_ n: String, _ type: UTType?, _ data: Data) -> URL? { let u = kinds.appendingPathComponent("\(tag)-\(n)"); guard let t = type else { try? data.write(to: u); return u }
        guard let img = NSBitmapImageRep(data: data)?.cgImage, let d = CGImageDestinationCreateWithURL(u as CFURL, t.identifier as CFString, 1, nil) else { return nil }; CGImageDestinationAddImage(d, img, nil); return CGImageDestinationFinalize(d) ? u : nil }
    let cases: [(String, () -> URL?)] = [("plain.png", { write("plain.png", nil, plain) }), ("plain.jpg", { write("plain.jpg", .jpeg, plain) }), ("plain.heic", { write("plain.heic", .heic, plain) }),
        ("tall.png", { write("tall.png", nil, SelfTest.picture(900, 30000, text: "t")) }), ("wide.png", { write("wide.png", nil, SelfTest.picture(12000, 700, text: "w")) }),
        ("12mb.png", { write("12mb.png", nil, SelfTest.picture(2364, 1773, noise: true)) }), ("33mb.png", { write("33mb.png", nil, SelfTest.picture(3800, 3000, noise: true)) })]
    for (n, make) in cases {
        someone(); guard let u = make() else { print("      \(n): this Mac cannot write it"); continue }
        let px = Thumbs.pixels(u) ?? .zero, mb = Double((try? fm.attributesOfItem(atPath: u.path)[.size] as? Int) ?? 0) / 1_048_576
        Paster.write([u]); spin(0.2); let r = pasteAndCount(1, 15); spin(4); let after = chips().count, a = alerts()
        print("      \(n) (\(Int(px.width))x\(Int(px.height)), \(String(format: "%.1f", mb)) MB): \(r.got) in the box after \(ms(r.first)), \(after) still there 4 s later\(a.isEmpty ? "" : "; Claude says \(a)")")
        cshot("kind-\(n)"); if steps.contains("probe"), n != "plain.png", n != "plain.jpg" { cprobe(n) }
        if !ctidy() { print("      not all came out again, stopped"); bad += 1; return }; spin(0.5)
    }

    // Question 5: drag the newest card into the message box
    someone(); samples(2); NSPasteboard.general.clearContents(); key(kVK_ANSI_S, .maskAlternate)
    if until(3, { strip() != nil }) != nil, let f = strip(), let b = box().map(frame) { spin(0.6); calm()
        let from = CGPoint(x: f.minX + 44, y: f.minY + 83), end = CGPoint(x: b.midX, y: b.midY)
        func mouse(_ t: CGEventType, _ p: CGPoint) { CGEvent(mouseEventSource: CGEventSource(stateID: .combinedSessionState), mouseType: t, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap) }
        mouse(.mouseMoved, from); spin(0.3); mouse(.leftMouseDown, from); spin(0.25); for i in 1...24 { let k = CGFloat(i) / 24; mouse(.leftMouseDragged, CGPoint(x: from.x + (end.x - from.x) * k, y: from.y + (end.y - from.y) * k)); spin(0.03) }; spin(0.6); mouse(.leftMouseUp, end)
        let t = until(10) { !chips().isEmpty }; spin(0.6); ok("dragging a card into the message box puts it there", chips().count == 1, "\(chips().count), \(ms(t))"); print("      the strip is \(strip() == nil ? "closed" : "still open") after the drop"); cshot("dragged")
        if strip() != nil { key(kVK_ANSI_S, .maskAlternate); spin(0.5) }; _ = ctidy(); spin(5)      // our own mouse moves must be old before someone() looks again
    } else { ok("drag: strip and box found", false) }

    // Another chat: what does ⌘K do in Claude? Only the kind of thing that gets the cursor is printed, nothing on the screen is read.
    someone(); key(kVK_ANSI_K, .maskCommand); spin(1.5); let cur = get(root, kAXFocusedUIElementAttribute).flatMap { get($0 as! AXUIElement, kAXRoleAttribute) as? String } ?? "nothing"
    print("      ⌘K: the cursor is now in \(cur)\(box() == nil ? "" : " (still a message box)")"); if box() == nil { calm(); for d in [true, false] { CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_Escape), keyDown: d)?.postToPid(chat.processIdentifier) }; spin(1); print("      after Esc: \(box() == nil ? "not back in the message box" : "back in the message box")") }
    if box() == nil { claudeNewChat() }

    // Claude's own key is a double tap on Option. Does it open by Handful's ⌥S?
    func windows() -> Int { ((CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]]) ?? []).filter { $0[kCGWindowOwnerPID as String] as? pid_t == chat.processIdentifier && (($0[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) }?.width ?? 0) > 100 }.count }
    let src = CGEventSource(stateID: .hidSystemState)
    func option(_ down: Bool) { let e = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(kVK_Option), keyDown: down); e?.flags = down ? .maskAlternate : []; e?.post(tap: .cghidEventTap) }
    func held(_ c: Int) { option(true); spin(0.05); for d in [true, false] { let e = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(c), keyDown: d); e?.flags = .maskAlternate; e?.post(tap: .cghidEventTap); spin(0.02) }; spin(0.03); option(false) }
    func shut() { for d in [true, false] { CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(kVK_Escape), keyDown: d)?.postToPid(chat.processIdentifier) }; spin(0.8) }
    someone(); guard inFront() else { print("      Claude is not in front, the double tap is not tried"); return }
    let w0 = windows(); option(true); spin(0.06); option(false); spin(0.12); option(true); spin(0.06); option(false); let opened = until(4) { windows() > w0 } != nil
    print("      a real double tap on Option: \(opened ? "Claude's quick box opens" : "nothing opens") (\(w0) windows before)"); if opened { spin(0.8); calm(); shut(); print("      closed again: \(windows() <= w0 ? "yes" : "no")"); if windows() > w0 { calm(); option(true); option(false); spin(0.1); option(true); option(false); spin(0.8) } }
    for (n, gap) in [("fast", 0.12), ("as a person", 0.3)] {
        someone(); guard inFront() else { break }; let before = windows(); held(kVK_ANSI_S); spin(gap); held(kVK_ANSI_S); spin(2)
        ok("⌥S twice, \(n): Claude's quick box stays away", windows() <= before, "\(before) to \(windows()) windows"); if windows() > before { shut() }; if strip() != nil { key(kVK_ANSI_S, .maskAlternate); spin(0.5) }
    }
    ok("Claude is still on the new chat, and empty", box() != nil && chips().isEmpty)
    cold()
}

// 0. The app, in front
let c = NSWorkspace.OpenConfiguration(); c.activates = true; NSWorkspace.shared.openApplication(at: NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle)!, configuration: c) { _, _ in }
let up = until(25) { chat = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first; return chat != nil && inFront() }; ok("\(to.app.name) comes to the front", up != nil, ms(up)); if up == nil { finish() }
var root = AXUIElementCreateApplication(chat.processIdentifier); AXUIElementSetMessagingTimeout(root, 2); AXUIElementSetAttributeValue(root, "AXManualAccessibility" as CFString, kCFBooleanTrue)
func get(_ e: AXUIElement, _ k: String) -> CFTypeRef? { var v: CFTypeRef?; AXUIElementCopyAttributeValue(e, k as CFString, &v); return v }
func frame(_ e: AXUIElement) -> CGRect { var a = CGPoint.zero, b = CGSize.zero; if let p = get(e, kAXPositionAttribute), let s = get(e, kAXSizeAttribute) { AXValueGetValue(p as! AXValue, .cgPoint, &a); AXValueGetValue(s as! AXValue, .cgSize, &b) }; return CGRect(origin: a, size: b) }
/// The text box with the cursor in it. Nothing else of the app is searched.
func box() -> AXUIElement? { guard let f = get(root, kAXFocusedUIElementAttribute) else { return nil }; let e = f as! AXUIElement; return ChatBox.stands(in: get(e, kAXRoleAttribute) as? String, get(e, "AXDOMClassList") as? [String] ?? [], frame(e).size) ? e : nil }
/// Everything around the text box that is not higher than a card, so never the whole window.
func card() -> AXUIElement? { guard var e = box() else { return nil }; let w = frame(e).width; for _ in 0..<12 { guard let p = get(e, kAXParentAttribute) else { break }; let q = p as! AXUIElement, f = frame(q); if f.height > 420 || f.width > w + 220 { break }; e = q }; return e }
func inCard(_ see: (AXUIElement, String, String, [String], Int) -> Void) { guard let c = card() else { return }; var n = 0
    func walk(_ e: AXUIElement, _ d: Int) { n += 1; if n > 1500 { return }; let r = get(e, kAXRoleAttribute) as? String ?? "?", t = [kAXDescriptionAttribute, kAXTitleAttribute].compactMap { get(e, $0) as? String }.first { !$0.isEmpty } ?? ""
        see(e, r, t, get(e, "AXDOMClassList") as? [String] ?? [], d); if e != box() { for k in (get(e, kAXChildrenAttribute) as? [AXUIElement]) ?? [] { walk(k, d + 1) } } }
    walk(c, 0) }
func pictures() -> [AXUIElement] { var a: [AXUIElement] = []; inCard { e, r, t, c, _ in if to.isPicture(r, t, c) { a.append(e) } }; return a }
func empty() -> Bool { guard let b = box() else { return false }; return (get(b, kAXNumberOfCharactersAttribute) as? Int ?? 0) <= 1 && pictures().isEmpty }
/// What the card is made of, for filling in `Target`. Text in the box itself is not shown.
func probe(_ n: String) { print("--- card, \(n)"); inCard { e, r, t, c, d in print(String(repeating: "  ", count: d) + "\(r) \(t.prefix(60)) .\(c.prefix(4).joined(separator: ".")) \(Int(frame(e).width))x\(Int(frame(e).height))") } }
func picture(_ n: String) { guard let c = card() else { return }; let f = frame(c).insetBy(dx: -10, dy: -10), p = Process(); p.launchPath = "/usr/sbin/screencapture"; p.arguments = ["-x", "-R", "\(Int(f.minX)),\(Int(f.minY)),\(Int(f.width)),\(Int(f.height))", "\(out)/\(n).png"]; try? p.run(); p.waitUntilExit() }
func tidy() { for _ in 0..<30 { guard let r = pictures().first else { return }; AXUIElementPerformAction(r, kAXPressAction as CFString); spin(0.35) } }

spin(1); if args[1] == "claude" { claudeNewChat() } else { key(to.newChat.0, to.newChat.1) }; let ready = until(12) { box() != nil }; ok("a new chat, with the cursor in its message box", ready != nil, ms(ready)); if ready == nil, args[1] != "claude" || !claudeFocus() { print("      signed out, or another screen? Nothing tried"); finish() }
if args[1] == "claude" { claudeOnlyChat(); leftovers() }
spin(0.6); if !empty() { print("      something is already in the message box. It is left alone, nothing tested"); bad += 1; finish() }
if steps.contains("probe") { probe("empty") }

// Another chat can run its self-test at the same time, with the same id. So: by its folder.
// The test copy, with samples and settings of its own. It has no OK for this app, so it copies and this test presses ⌘V, just like a person
let p0 = Process(); p0.launchPath = "/usr/bin/open"; p0.arguments = ["-n", "-g", copy, "--args", "--demo", tmp.path]; try? p0.run(); p0.waitUntilExit()
_ = until(6) { pid = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle(path: copy)?.bundleIdentifier ?? "").first { $0.bundleURL?.standardizedFileURL.path == URL(fileURLWithPath: copy).standardizedFileURL.path }?.processIdentifier ?? 0; return pid != 0 }; ok("the test copy runs", pid != 0); if pid == 0 { finish() }; spin(1)
func strip() -> CGRect? { ((CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]]) ?? []).filter { $0[kCGWindowOwnerPID as String] as? pid_t == pid }.compactMap { ($0[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) } }.first { $0.height == Strip.height && $0.width >= 280 } }
func files() -> Int { (NSPasteboard.general.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL])?.filter { $0.lastPathComponent.hasPrefix(tag) }.count ?? 0 }

/// ⌥S, pick with letters, copy, ⌘V, count, take them out again.
func round(_ letters: [Int], _ n: String) {
    NSPasteboard.general.clearContents(); key(kVK_ANSI_S, .maskAlternate); let s = until(3) { strip() != nil }; ok("\(n): ⌥S opens the strip over \(to.app.name)", s != nil, ms(s)); if s == nil { return }; spin(0.4)
    if let f = strip(), let c = card().map(frame) { print("      strip \(Int(f.width)) wide at \(Int(f.minX)),\(Int(f.minY)); message box \(Int(c.width))x\(Int(c.height)) at \(Int(c.minX)),\(Int(c.minY)); \(f.intersects(c) ? "it covers the message box" : "beside each other")") }
    for l in letters { key(l); spin(0.15) }; key(kVK_ANSI_C, .maskCommand); let k = until(4) { files() == letters.count }; ok("\(n): \(letters.count) on the clipboard, strip closed", k != nil && strip() == nil, ms(k)); if k == nil { return }
    let b = until(3) { box() != nil }; ok("\(n): the cursor is still in the message box", b != nil); if b == nil { return }
    key(kVK_ANSI_V, .maskCommand); let v = until(12) { pictures().count >= letters.count }; spin(0.6); let got = pictures().count; ok("\(n): ⌘V puts all \(letters.count) in the message box", got == letters.count, "\(got), \(ms(v))"); picture(n)
    if steps.contains("probe") { probe(n) }; tidy(); let e = until(3, empty); ok("\(n): taken out again", e != nil)
}
if args[1] == "claude" { claude(); finish() }
round([kVK_ANSI_A], "one"); if empty() { round([kVK_ANSI_D, kVK_ANSI_A, kVK_ANSI_S], "three") }
finish()
