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
/// Is macOS asking something, like a permission? On 31 Dec 2026 the mouse of this test landed on such a question. The answer is the user's, so then no key and no click at all.
func asking() -> Bool { ((CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]]) ?? []).contains { ["UserNotificationCenter", "SecurityAgent", "universalAccessAuthWarn", "CoreServicesUIAgent", "coreautha", "LocalAuthenticationRemoteService"].contains($0[kCGWindowOwnerName as String] as? String ?? "") && (($0[kCGWindowBounds as String] as? NSDictionary)?["Height"] as? Double ?? 0) > 60 } }
/// Why nothing may be touched now. Nil: go ahead.
func hands() -> String? { micBusy() ? "a microphone is in use" : asking() ? "macOS asks something, only the user may answer" : nil }
if CommandLine.arguments.contains("--mic") { let w = hands(); print(w ?? "free"); exit(w == nil ? 0 : 1) }
if let w = hands() { print("\(w), nothing tested"); exit(3) }

/// What is different per app. Each app has a chat of its own that fills this in.
struct Target {
    let app: ChatApp
    var newChat: (Int, CGEventFlags) = (kVK_ANSI_N, .maskCommand)
    /// Is this part of the card one attached picture? Role, description or title, classes.
    var isPicture: (String, String, [String]) -> Bool = { r, d, _ in r == kAXButtonRole && d.lowercased().hasPrefix("remove") }
}
let targets = ["claude": Target(app: ChatApp.all[1], isPicture: { r, d, _ in r == kAXButtonRole && d.lowercased().contains("remove") }), "chatgpt": Target(app: ChatApp.all[2], newChat: (kVK_ANSI_N, [.maskCommand, .maskShift]), isPicture: { r, d, _ in r == kAXButtonRole && (d.hasPrefix("Remove handful-check") || d == "Remove image") }), "gemini": Target(app: ChatApp.all[3])]

/// A chat in a browser: ./any.sh web <folder>. gemini.google.com signed out, and a page of our own with a message box, in Chrome for Testing with a fresh profile.
/// The test copy copies, the test presses ⌘V and drags, just like a person. Never the real Chrome, nothing is signed in, no button of the page is pressed.
func webTest(_ out: String, _ copy: String) -> Never {
    let fm = FileManager.default, tmp = fm.temporaryDirectory.appendingPathComponent("handful-web-\(getpid())"), saved = tmp.appendingPathComponent("saved"), profile = tmp.appendingPathComponent("profile")
    try! fm.createDirectory(at: saved, withIntermediateDirectories: true)
    let chrome = URL(fileURLWithPath: ProcessInfo.processInfo.environment["PW_CHROME"] ?? NSHomeDirectory() + "/.claude/tools/Chrome for Testing.app/Contents/MacOS/Google Chrome for Testing")
    let app = chrome.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    guard Bundle(url: app)?.bundleIdentifier == "com.google.chrome.for.testing" else { print("Chrome for Testing is not here, nothing tested"); exit(3) }
    // No more test browsers than the Mac can take: 8 by day, 5 from 23:30 to 08:30
    func running() -> Int {
        let count = Process(), pipe = Pipe(); count.executableURL = URL(fileURLWithPath: "/bin/zsh"); count.standardOutput = pipe
        count.arguments = ["-c", "ps -axo command= | grep -E '^/([^ ]| [^-])*/((chrome-headless-shell|Google Chrome for Testing)( -|$)|(Google Chrome|Chromium) .*--headless)' | grep -v -e '--type=' | wc -l"]
        try! count.run(); let n = Int(String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)) ?? 99; count.waitUntilExit(); return n
    }
    func most() -> Int { let t = Calendar.current.dateComponents([.hour, .minute], from: Date()), m = t.hour! * 60 + t.minute!; return m >= 23 * 60 + 30 || m < 8 * 60 + 30 ? 5 : 8 }
    // A place may come free in a moment. Not longer: the screen is ours meanwhile
    guard until(120, { if running() < most() { return true }; spin(5); return false }) != nil else { print("\(running()) test browsers run already, the most is \(most()): nothing tested"); exit(3) }

    let tag = "handful-check", now = Date()
    for i in 1...11 { _ = SelfTest.file(saved, "\(tag)-\(i).png", SelfTest.picture(1120, 600, hue: CGFloat(i) / 12, text: "\(i)"), age: Double(i) * 5 + 10, from: now) }      // one series of eleven
    let page = tmp.appendingPathComponent("chat.html")
    try! """
    <!doctype html><meta charset=utf-8><title>hf:ready:0::</title>
    <style>body{margin:0;height:100vh;display:flex;flex-direction:column;justify-content:flex-end;align-items:center;background:#eee;font:14px system-ui}#c{width:660px;margin-bottom:24px;background:#fff;border-radius:24px;padding:16px}#b{min-height:48px;outline:none}</style>
    <p>A made-up chat page for a test of Handful. Nothing can be sent from here.</p><div id=c><div id=b contenteditable role=textbox aria-multiline=true aria-label="Test message box"></div></div>
    <script>let n=0;for(const k of ['paste','drop'])b.addEventListener(k,e=>{e.preventDefault();const f=[...(e.clipboardData||e.dataTransfer).files];document.title=`hf:${k}:${f.length}:${f.map(x=>x.name).join('|')}:${++n}`});addEventListener('dragover',e=>e.preventDefault());b.focus()</script>
    """.write(to: page, atomically: true, encoding: .utf8)

    let before = NSWorkspace.shared.frontmostApplication, clip = Paster.snapshot(), mouse = NSEvent.mouseLocation, top = NSScreen.screens[0].frame.maxY
    var chat: NSRunningApplication?, copyPid: pid_t = 0
    func finish() -> Never {
        if copyPid != 0 { kill(copyPid, SIGTERM) }; if let c = chat { kill(c.processIdentifier, SIGTERM) }
        Paster.restore(clip); CGWarpMouseCursorPosition(CGPoint(x: mouse.x, y: top - mouse.y)); before?.activate(); spin(1)
        print((try? String(contentsOf: tmp.appendingPathComponent("said.txt"), encoding: .utf8)) ?? "Handful said nothing"); try? fm.removeItem(at: tmp)
        print(bad == 0 ? "ALL PASS" : "\(bad) FAILED"); exit(bad == 0 ? 0 : 1)
    }
    func calm() { if let w = hands() { print("\(w), stopped here"); bad += 1; finish() } }
    func inFront() -> Bool { chat != nil && NSWorkspace.shared.frontmostApplication?.processIdentifier == chat!.processIdentifier }
    func key(_ c: Int, _ f: CGEventFlags = []) { guard c != kVK_Return, c != kVK_ANSI_KeypadEnter else { fatalError("never Return") }; calm(); guard inFront() else { print("      the test browser is not in front, key left out"); bad += 1; return }
        for d in [true, false] { let e = CGEvent(keyboardEventSource: CGEventSource(stateID: .combinedSessionState), virtualKey: CGKeyCode(c), keyDown: d); e?.flags = f; e?.post(tap: .cghidEventTap) } }

    var root: AXUIElement!
    /// A browser of its own for each of the two pages, so the page that is tested is the one in front.
    func start(_ url: String, _ n: Int) {
        if let c = chat { kill(c.processIdentifier, SIGTERM); _ = until(8) { c.isTerminated }; chat = nil }
        let how = NSWorkspace.OpenConfiguration(); how.activates = true; how.createsNewApplicationInstance = true
        how.arguments = ["--user-data-dir=\(profile.path)-\(n)", "--no-first-run", "--no-default-browser-check", "--use-mock-keychain", "--password-store=basic", "--force-renderer-accessibility", "--lang=en-GB", "--window-size=1440,900", "--window-position=40,40", url]
        calm(); NSWorkspace.shared.openApplication(at: app, configuration: how) { a, _ in DispatchQueue.main.async { chat = a } }
        let up = until(25, inFront); ok("Chrome for Testing comes to the front", up != nil, ms(up)); if up == nil { finish() }
        root = AXUIElementCreateApplication(chat!.processIdentifier); AXUIElementSetMessagingTimeout(root, 2)
    }
    func get(_ e: AXUIElement, _ k: String) -> CFTypeRef? { var v: CFTypeRef?; AXUIElementCopyAttributeValue(e, k as CFString, &v); return v }
    func frame(_ e: AXUIElement) -> CGRect { var a = CGPoint.zero, b = CGSize.zero; if let p = get(e, kAXPositionAttribute), let s = get(e, kAXSizeAttribute) { AXValueGetValue(p as! AXValue, .cgPoint, &a); AXValueGetValue(s as! AXValue, .cgSize, &b) }; return CGRect(origin: a, size: b) }
    func box() -> AXUIElement? { guard let f = get(root, kAXFocusedUIElementAttribute) else { return nil }; let e = f as! AXUIElement; return ChatBox.stands(in: get(e, kAXRoleAttribute) as? String, get(e, "AXDOMClassList") as? [String] ?? [], frame(e).size) ? e : nil }
    func window() -> AXUIElement? { get(root, kAXFocusedWindowAttribute).map { $0 as! AXUIElement } }
    func title() -> String { window().flatMap { get($0, kAXTitleAttribute) as? String } ?? "" }
    /// Only a part of our own window: around the message box and the strip.
    func picture(_ n: String, _ r: CGRect) { guard let w = window() else { return }; let f = r.intersection(frame(w)); let p = Process(); p.launchPath = "/usr/sbin/screencapture"; p.arguments = ["-x", "-R", "\(Int(f.minX)),\(Int(f.minY)),\(Int(f.width)),\(Int(f.height))", "\(out)/\(n).png"]; try? p.run(); p.waitUntilExit() }

    let t = Process(); func openCopy() { t.launchPath = "/usr/bin/open"; t.arguments = ["-n", "-g", copy, "--args", "--demo", tmp.path]; try? t.run(); t.waitUntilExit() }
    func strip() -> CGRect? { ((CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]]) ?? []).filter { $0[kCGWindowOwnerPID as String] as? pid_t == copyPid }.compactMap { ($0[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) } }.first { $0.height == Strip.height && $0.width >= 280 } }
    func files() -> [String] { ((NSPasteboard.general.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []).map(\.lastPathComponent).filter { $0.hasPrefix(tag) } }
    func showStrip(_ n: String) -> CGRect? { key(kVK_ANSI_S, .maskAlternate); let s = until(3) { strip() != nil }; ok("\(n): ⌥S opens the strip", s != nil, ms(s)); spin(0.4); return strip() }
    func compare(_ n: String, _ s: CGRect, _ b: CGRect) { let c = s.intersection(b); print("      \(n): strip \(Int(s.width))x\(Int(s.height)) at \(Int(s.minX)),\(Int(s.minY)); typing area \(Int(b.width))x\(Int(b.height)) at \(Int(b.minX)),\(Int(b.minY)); \(c.isNull ? "the strip does not cover it: \(s.minY >= b.maxY ? "\(Int(s.minY - b.maxY)) points under it" : "\(Int(b.minY - s.maxY)) points above it")" : "THE STRIP COVERS \(Int(c.height)) of its \(Int(b.height)) points")") }

    // 1. A new chat on the real site
    start("https://gemini.google.com/app", 1)
    let ready = until(30) { box() != nil && title().contains("Gemini") }
    ok("gemini.google.com, signed out: a new chat opens with the cursor in its message box", ready != nil, ms(ready))
    openCopy(); _ = until(6) { copyPid = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle(path: copy)?.bundleIdentifier ?? "").first { $0.bundleURL?.standardizedFileURL.path == URL(fileURLWithPath: copy).standardizedFileURL.path }?.processIdentifier ?? 0; return copyPid != 0 }      // other checkouts have a test copy with the same id; ok("the test copy runs", copyPid != 0); if copyPid == 0 { finish() }; spin(1)
    if ready != nil, let b = box() {
        spin(2); let at = frame(b)
        if let s = showStrip("gemini") {
            compare("new chat", s, at); picture("web-gemini-strip", s.union(at).insetBy(dx: -90, dy: -70))
            key(kVK_ANSI_S, .maskAlternate); _ = until(3) { strip() == nil }; spin(0.4); ok("gemini: the cursor is still in the message box after the strip closes", box() != nil)
        }
        NSPasteboard.general.clearContents()
        if showStrip("gemini") != nil {
            for l in [kVK_ANSI_D, kVK_ANSI_A, kVK_ANSI_S] { key(l); spin(0.15) }; key(kVK_ANSI_C, .maskCommand); let k = until(4) { files().count == 3 }; ok("gemini: three on the clipboard", k != nil, ms(k)); spin(0.4)
            if box() != nil, k != nil { key(kVK_ANSI_V, .maskCommand); spin(5); picture("web-gemini-after-paste", at.insetBy(dx: -200, dy: -190)); print("      gemini: what ⌘V did is in web-gemini-after-paste.png") }
        }
    } else { print("      no message box (a question first, or another screen?): nothing pressed on that page") }

    // 2. A page of our own with the box at the bottom, as in a chat that has begun: what arrives
    start(page.absoluteString, 2)
    let there = until(15) { title().hasPrefix("hf:ready") && box() != nil && inFront() }; ok("our own chat page is there, with the cursor in its box", there != nil, ms(there)); if there == nil { finish() }; spin(1)
    let at = frame(box()!)
    func got() -> (kind: String, names: [String])? { let p = title().components(separatedBy: ":"); return p.count > 4 && p[0] == "hf" && p[1] != "ready" ? (p[1], p[3].components(separatedBy: "|")) : nil }
    func arrive(_ n: String, _ kind: String, _ want: [String]) { let start = Date(); let v = until(8) { got()?.kind == kind && got()?.names == want }; let g = got(); ok(n, v != nil, v != nil ? "\(want.count) in order, \(Int(Date().timeIntervalSince(start) * 1000)) ms" : "got \(g.map { "\($0.kind) \($0.names.count): \($0.names.joined(separator: " "))" } ?? "nothing")") }
    for (label, letters, want) in [("one", [kVK_ANSI_A], [1]), ("three", [kVK_ANSI_D, kVK_ANSI_A, kVK_ANSI_S], [3, 1, 2])] {
        NSPasteboard.general.clearContents(); guard let s = showStrip(label) else { continue }; if label == "one" { compare("chat that has begun", s, at); picture("web-page-strip", s.union(at).insetBy(dx: -60, dy: -40)) }
        for l in letters { key(l); spin(0.15) }; key(kVK_ANSI_C, .maskCommand); let k = until(4) { files().count == want.count }; ok("\(label): \(want.count) on the clipboard", k != nil, ms(k)); if k == nil { continue }; spin(0.3)
        key(kVK_ANSI_V, .maskCommand); arrive("\(label): ⌘V puts them in the box", "paste", want.map { "\(tag)-\($0).png" })
    }
    // All eleven of the series, one more than Gemini takes
    NSPasteboard.general.clearContents(); if showStrip("eleven") != nil { key(kVK_ANSI_A, .maskCommand); spin(0.3); key(kVK_ANSI_C, .maskCommand); let k = until(4) { files().count == 11 }; ok("eleven: ⌘A and ⌘C put eleven on the clipboard", k != nil, "\(files().count)"); if k != nil { spin(0.3); let want = files(); key(kVK_ANSI_V, .maskCommand); arrive("eleven: ⌘V puts them all in the box", "paste", want) } }

    // 3. Dragging out of the strip: the first card, to the message box
    func drag(_ a: CGPoint, _ b: CGPoint) { calm()
        func post(_ t: CGEventType, _ p: CGPoint) { CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap); spin(0.05) }
        post(.mouseMoved, a); spin(0.2); post(.leftMouseDown, a); for i in 1...16 { post(.leftMouseDragged, CGPoint(x: a.x + (b.x - a.x) * Double(i) / 16, y: a.y + (b.y - a.y) * Double(i) / 16)) }; spin(0.3); post(.leftMouseDragged, b); spin(0.2); post(.leftMouseUp, b) }
    if let s = showStrip("drag") {
        // A card starts 13 points in, under the head of 42 points, and is 72 high
        drag(CGPoint(x: s.minX + 46, y: s.minY + 83), CGPoint(x: at.midX, y: at.midY))
        let v = until(8) { got()?.kind == "drop" }; let g = got(); ok("drag: a picture dragged from the strip lands in the box", v != nil && g?.names.count == 1, g.map { "\($0.kind): \($0.names.joined(separator: " "))" } ?? "nothing")
        spin(0.6); ok("drag: the strip is closed afterwards", strip() == nil); ok("drag: the cursor is still in the box", box() != nil)
    }
    finish()
}
if CommandLine.arguments.count > 3 && CommandLine.arguments[1] == "web" { webTest(CommandLine.arguments[2], CommandLine.arguments[3]) }

let args = CommandLine.arguments
guard args.count > 3, let to = targets[args[1]], let bundle = to.app.here() else { print("this app is not on this Mac, nothing tested"); exit(3) }
let out = args[2], copy = args[3], steps = args.dropFirst(4), fm = FileManager.default
guard Access.may(bundle) else { print("no permission for this test tool, nothing tested"); exit(3) }
let tmp = fm.temporaryDirectory.appendingPathComponent("handful-any-\(getpid())"), saved = tmp.appendingPathComponent("saved"); try! fm.createDirectory(at: saved, withIntermediateDirectories: true)
let tag = "handful-check", now = Date(), sizes = [(1120, 600), (390, 780), (1280, 800), (900, 500)]
for (i, v) in sizes.enumerated() { _ = SelfTest.file(saved, "\(tag)-\(i + 1).png", SelfTest.picture(v.0, v.1, hue: CGFloat(i) / 4, text: "\(i + 1)"), age: Double(i) * 40 + 20, from: now) }

let before = NSWorkspace.shared.frontmostApplication, had = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first, clip = Paster.snapshot(), mouse = NSEvent.mouseLocation, top = NSScreen.screens[0].frame.maxY
var chat: NSRunningApplication!, pid: pid_t = 0, enhanced = false, restore: String?, boxSays: () -> String = { "" }, lastWords: () -> Void = {}
func inFront() -> Bool { NSWorkspace.shared.frontmostApplication?.processIdentifier == chat?.processIdentifier }
func finish() -> Never {
    let last = lastWords; lastWords = {}; last()
    if let m = restore { NSWorkspace.shared.open(URL(string: "codex://threads/new?mode=\(m)")!); spin(3); print("      ChatGPT put back to \(m) mode; its box says: \(boxSays())") }
    if enhanced, had != nil { AXUIElementSetAttributeValue(AXUIElementCreateApplication(chat.processIdentifier), "AXEnhancedUserInterface" as CFString, kCFBooleanFalse) }
    if pid != 0 { kill(pid, SIGTERM) }; Paster.restore(clip); CGWarpMouseCursorPosition(CGPoint(x: mouse.x, y: top - mouse.y))
    if had == nil { chat?.terminate() }; before?.activate()       // opened by this test: closed again. Never one that was already open
    print((try? String(contentsOf: tmp.appendingPathComponent("said.txt"), encoding: .utf8)) ?? "Handful said nothing"); try? fm.removeItem(at: tmp)
    print(bad == 0 ? "ALL PASS" : "\(bad) FAILED"); exit(bad == 0 ? 0 : 1)
}
func calm() { if let w = hands() { print("\(w), stopped here"); bad += 1; finish() } }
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
func page() -> AXUIElement? { guard var e = composer() else { return nil }; for _ in 0..<60 { if get(e, kAXRoleAttribute) as? String == "AXWebArea" { return e }; guard let p = get(e, kAXParentAttribute) else { break }; e = p as! AXUIElement }; return nil }
func claudeOnlyChat() {
    let u = page().flatMap { get($0, "AXURL") as? URL }, shape = u.map { "\($0.scheme ?? "")://\($0.host ?? "")/\($0.pathComponents.dropFirst().first ?? "")" } ?? "no address"
    ok("Claude: this is the page of a new normal chat", u?.path == "/new", shape)
    if u?.path != "/new" { print("      another part of the app, so nothing is tried"); finish() }
}
/// Like card(), but Claude's card grows with many pictures, and anything much wider than the box is not the card.
/// The new chat's message box, also when the cursor left it. Removing a picture moves the cursor away, and then box() sees nothing: measured 31 Dec 2026.
var lastBox: AXUIElement?
func composer() -> AXUIElement? {
    if let b = box() { lastBox = b; return b }
    if let b = lastBox, get(b, kAXRoleAttribute) as? String == kAXTextAreaRole, frame(b).width >= 280 { return b }
    for p in pages() where (get(p, "AXURL") as? URL)?.path == "/new" { if let b = every(p, [kAXTextAreaRole]).first(where: { frame($0).width >= 280 }) { lastBox = b; return b } }
    return nil }
func cursorBack() { guard box() == nil, let b = composer() else { return }; calm(); AXUIElementSetAttributeValue(b, kAXFocusedAttribute as CFString, kCFBooleanTrue); spin(0.5) }
func claudeCard() -> AXUIElement? { guard var e = composer() else { return nil }; let w = frame(e).width; for _ in 0..<12 { guard let p = get(e, kAXParentAttribute) else { break }; let q = p as! AXUIElement, f = frame(q); if f.height > 520 || f.width > w + 90 { break }; e = q }; return e }
func claudeWalk(_ see: (AXUIElement, String, String, [String], Int) -> Void) { guard let c = claudeCard() else { return }; var n = 0
    func walk(_ e: AXUIElement, _ d: Int) { n += 1; if n > 2500 { return }; let r = get(e, kAXRoleAttribute) as? String ?? "?", t = [kAXDescriptionAttribute, kAXTitleAttribute].compactMap { get(e, $0) as? String }.first { !$0.isEmpty } ?? ""
        see(e, r, t, get(e, "AXDOMClassList") as? [String] ?? [], d); if e != composer() { for k in (get(e, kAXChildrenAttribute) as? [AXUIElement]) ?? [] { walk(k, d + 1) } } }
    walk(c, 0) }
func chips() -> [(AXUIElement, String)] { var a: [(AXUIElement, String)] = []; claudeWalk { e, r, t, c, _ in if to.isPicture(r, t, c) { a.append((e, t)) } }; return a }
/// What the card is made of. No text that is written on the screen, only names of buttons and pictures.
func cprobe(_ n: String) { print("--- card, \(n)"); claudeWalk { e, r, t, c, d in print(String(repeating: "  ", count: min(d, 14)) + "\(r) \([kAXButtonRole, kAXImageRole, "AXGroup"].contains(r) ? String(t.prefix(50)) : t.isEmpty ? "" : "(\(t.count) characters)") .\(c.prefix(3).joined(separator: ".")) \(Int(frame(e).width))x\(Int(frame(e).height))") } }
/// Pictures of the message box only: the text and what is attached, nothing around it.
func cshot(_ n: String) { guard let b = composer() else { return }; let f = chips().reduce(frame(b)) { $0.union(frame($1.0)) }.insetBy(dx: -28, dy: -28), p = Process(); p.launchPath = "/usr/sbin/screencapture"; p.arguments = ["-x", "-R", "\(Int(f.minX)),\(Int(f.minY)),\(Int(f.width)),\(Int(f.height))", "\(out)/\(n).png"]; try? p.run(); p.waitUntilExit() }
/// Error words of the app, from the places it marks as an alert. Only short ones about files and pictures.
func alerts() -> [String] { guard let w = page() else { return [] }; var found: [String] = [], n = 0
    func words(_ e: AXUIElement, _ d: Int) { for k in [kAXValueAttribute, kAXDescriptionAttribute, kAXTitleAttribute] { if let s = get(e, k) as? String, s.count < 200, s.range(of: "(?i)file|image|picture|upload|large|size|pixel|maximum|limit|support|too |only", options: .regularExpression) != nil, !found.contains(s) { found.append(s) } }; if d < 6 { for c in (get(e, kAXChildrenAttribute) as? [AXUIElement]) ?? [] { words(c, d + 1) } } }
    func walk(_ e: AXUIElement) { n += 1; if n > 4000 { return }; let sub = get(e, kAXSubroleAttribute) as? String ?? ""; if sub.hasPrefix("AXApplicationAlert") || sub == "AXApplicationStatus" { words(e, 0); return }; for c in (get(e, kAXChildrenAttribute) as? [AXUIElement]) ?? [] { walk(c) } }
    walk(w); return found }
func ctidy() -> Bool { for _ in 0..<60 { guard let r = chips().first else { break }; AXUIElementPerformAction(r.0, kAXPressAction as CFString); spin(0.25) }; defer { cursorBack() }; return composer() != nil && until(3) { chips().isEmpty } != nil }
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
func boxText() -> String { (composer().flatMap { get($0, kAXValueAttribute) as? String } ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
func onlyOurs() -> Bool { let t = boxText(); return !t.isEmpty && t.replacingOccurrences(of: words, with: "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
func wipe() { if onlyOurs() { key(kVK_ANSI_A, .maskCommand); spin(0.2); key(kVK_Delete); spin(0.6) } }
/// What an earlier run of this test may have left behind, and nothing else: its own words, and pictures with its own name.
func leftovers() { cursorBack(); if composer() == nil { return }; if onlyOurs() { print("      the made-up text of an earlier run is still in the box: taken out"); wipe() }
    for _ in 0..<30 { guard let r = chips().first(where: { $0.1.contains(tag) }) else { break }; print("      a sample of an earlier run: taken out"); AXUIElementPerformAction(r.0, kAXPressAction as CFString); spin(0.4) }
    cursorBack() }
func state() -> String { if composer() == nil { return "no message box" }; let t = boxText(), n = chips().count; return (box() == nil ? "not the cursor, and " : "the cursor, and ") + (t.isEmpty ? "no text" : t == words ? "the made-up text" : "\(t.count) characters") + " and \(n) picture\(n == 1 ? "" : "s")" }
func openLink(_ link: String) -> Double? { calm(); let t = Date(); NSWorkspace.shared.open(URL(string: link)!); spin(0.3); return until(12) { inFront() && box() != nil }.map { _ in Date().timeIntervalSince(t) } }

/// What the app's own link to a new chat does, for ⌥⇧X.
func link() {
    // The cursor on something else than the box, which is where it is after removing a picture: does the link bring it back, and does ⌘V still land?
    someone(); cursorBack(); if empty(), let n = put([kVK_ANSI_A]), n == 1 { _ = pasteAndCount(1); spin(2)
        if let r = chips().first { AXUIElementPerformAction(r.0, kAXPressAction as CFString); spin(1) }
        let away = box() == nil; _ = openLink(to.app.fresh!); spin(1); print("      after removing a picture the cursor is \(away ? "not " : "")in the box; after the link it is \(box() == nil ? "not " : "")in the box")
        if box() == nil { Paster.write([saved.appendingPathComponent("\(tag)-1.png")]); let r = pasteAndCount(1, 8); print("      ⌘V with the cursor outside the box: \(r.got) picture in the box") }
        _ = ctidy() }
    let fresh = to.app.fresh!
    someone(); cursorBack(); guard empty() else { print("      link: the box is not empty (\(state())), not tried"); return }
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
/// Handful's own check, the one it runs right before it pastes, and what becomes of VoiceOver's switch after it. Here Handful lends it 4 seconds, not 30.
func gptWake() {
    let loud = "AXEnhancedUserInterface" as CFString
    func state() -> String { var v: CFTypeRef?; let r = AXUIElementCopyAttributeValue(root, loud, &v); return r == .success ? ((v as? Bool).map { $0 ? "on" : "off" } ?? "not a yes or no") : "cannot be read (\(r.rawValue))" }
    func ask(_ h: ChatBox) -> String { var a: Bool?; let t = Date(); h.typing(chat.processIdentifier, bundle, seconds: 8) { a = $0 }; _ = until(12) { a != nil }; return a == true ? "box after \(ms(Date().timeIntervalSince(t)))" : "no box" }
    print("      FINDING: the switch before anything: \(state())")
    ChatBox.lending = 4; let h = ChatBox(), first = ask(h); enhanced = true
    print("      FINDING: Handful's own check, first time: \(first); the switch reads \(state())")
    if first == "no box" {
        let windows = get(root, kAXWindowsAttribute) as? [AXUIElement] ?? [], cursor = get(root, kAXFocusedUIElementAttribute).map { get($0 as! AXUIElement, kAXRoleAttribute) as? String ?? "?" } ?? "none"
        print("      \(windows.count) window(s) \(windows.map { "\(Int(frame($0).width))x\(Int(frame($0).height))" }.joined(separator: " ")), cursor in: \(cursor)"); return }
    spin(5.5); print("      FINDING: after Handful switched it off: reads \(state()), the box is \(box() != nil ? "still there" : "gone")")
    spin(10); print("      FINDING: 10 s later: the box is \(box() != nil ? "still there" : "gone")")
    print("      FINDING: asked a second time: \(ask(h))")
    // Somebody who really uses VoiceOver: it is on before Handful asks, so Handful has to leave it on
    spin(5.5); let r = AXUIElementSetAttributeValue(root, loud, kCFBooleanTrue); spin(0.5); let before = state(); _ = ask(ChatBox()); spin(5.5)
    print("      FINDING: on already (answer \(r.rawValue), reads \(before)): after Handful's time it reads \(state()), the box is \(box() != nil ? "there" : "gone")")
    AXUIElementSetAttributeValue(root, loud, kCFBooleanTrue); _ = until(8) { box() != nil }      // on for the rest of this test
}
/// ChatGPT: only its own composer (parts named "composer..."), so never a greeting or a suggestion around it.
func gptCard() -> AXUIElement? { guard let b = box() else { return nil }; let w = frame(b).width; var e = b, found: AXUIElement?
    for _ in 0..<14 { guard let p = get(e, kAXParentAttribute) else { break }; e = p as! AXUIElement; let f = frame(e); if f.height > 460 || f.width > w + 220 { break }
        if (get(e, "AXDOMClassList") as? [String] ?? []).contains(where: { $0.hasPrefix("composer") }) { found = e } }
    if let found { return found }
    e = b; for _ in 0..<8 { guard let p = get(e, kAXParentAttribute) else { break }; let q = p as! AXUIElement, f = frame(q); if f.height > 220 || f.width > w + 80 { break }; e = q }
    return e }
/// Everything around the text box that is not higher than a card, so never the whole window.
func card() -> AXUIElement? { if args[1] == "chatgpt" { return gptCard() }; guard var e = box() else { return nil }; let w = frame(e).width; for _ in 0..<12 { guard let p = get(e, kAXParentAttribute) else { break }; let q = p as! AXUIElement, f = frame(q); if f.height > 420 || f.width > w + 220 { break }; e = q }; return e }
func inCard(_ see: (AXUIElement, String, String, [String], Int) -> Void) { guard let c = card() else { return }; var n = 0
    func walk(_ e: AXUIElement, _ d: Int) { n += 1; if n > 1500 { return }; let r = get(e, kAXRoleAttribute) as? String ?? "?", t = [kAXDescriptionAttribute, kAXTitleAttribute].compactMap { get(e, $0) as? String }.first { !$0.isEmpty } ?? ""
        see(e, r, t, get(e, "AXDOMClassList") as? [String] ?? [], d); if e != box() { for k in (get(e, kAXChildrenAttribute) as? [AXUIElement]) ?? [] { walk(k, d + 1) } } }
    walk(c, 0) }
func pictures() -> [AXUIElement] { var a: [AXUIElement] = []; inCard { e, r, t, c, _ in if to.isPicture(r, t, c) { a.append(e) } }; return a }
func empty() -> Bool { guard let b = box() else { return false }; if args[1] == "chatgpt", (get(b, kAXValueAttribute) as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) == "Ask ChatGPT" { return pictures().isEmpty }; return (get(b, kAXNumberOfCharactersAttribute) as? Int ?? 0) <= 1 && pictures().isEmpty }
/// What the card is made of, for filling in `Target`. Text in the box itself is not shown.
func probe(_ n: String) { print("--- card, \(n)"); inCard { e, r, t, c, d in print(String(repeating: "  ", count: d) + "\(r) \(t.prefix(60)) .\(c.prefix(4).joined(separator: ".")) \(Int(frame(e).width))x\(Int(frame(e).height))") } }
func picture(_ n: String) { guard let c = card() else { return }; let f = frame(c).insetBy(dx: -10, dy: -10), p = Process(); p.launchPath = "/usr/sbin/screencapture"; p.arguments = ["-x", "-R", "\(Int(f.minX)),\(Int(f.minY)),\(Int(f.width)),\(Int(f.height))", "\(out)/\(n).png"]; try? p.run(); p.waitUntilExit() }
func tidy() { for _ in 0..<30 { guard let r = pictures().first else { return }; AXUIElementPerformAction(r, kAXPressAction as CFString); spin(0.35) } }

spin(args[1] == "chatgpt" && had == nil ? 7 : 1); if args[1] == "claude" { claudeNewChat() } else { key(to.newChat.0, to.newChat.1) }; if args[1] == "chatgpt" { gptWake() }; let ready = until(12) { box() != nil }; ok("a new chat, with the cursor in its message box", ready != nil, ms(ready)); if ready == nil, args[1] != "claude" || !claudeFocus() { if args[1] == "chatgpt", let f = get(root, kAXFocusedUIElementAttribute) { let e = f as! AXUIElement; print("      the cursor is in: \(get(e, kAXRoleAttribute) as? String ?? "?") .\((get(e, "AXDOMClassList") as? [String] ?? []).joined(separator: ".")) \(Int(frame(e).width))x\(Int(frame(e).height))") }; print("      signed out, or another screen? Nothing tried"); finish() }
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
// MARK: ChatGPT
// ./any.sh chatgpt <folder> 180 [all]. Without "all" it only looks: nothing is uploaded.
// Only a temporary chat (never in the history), only when its box says "Ask ChatGPT" (Codex and Work say something else), at most 15 made-up files a night.
func chatgpt() -> Never {
    let out15 = "build/chatgpt-files.txt"
    var used: Int { Int((try? String(contentsOfFile: out15, encoding: .utf8)) ?? "") ?? 0 }
    func spend(_ n: Int) -> Bool { guard used + n <= 15 else { print("      \(used) of 15 files used, \(n) more is too many: left out"); return false }; try! "\(used + n)".write(toFile: out15, atomically: true, encoding: .utf8); return true }
    func window() -> CGRect { get(root, kAXFocusedWindowAttribute).map { frame($0 as! AXUIElement) } ?? .zero }
    func names() -> [String] { pictures().map { e in let d = [kAXDescriptionAttribute, kAXTitleAttribute].compactMap { get(e, $0) as? String }.first { !$0.isEmpty } ?? ""; return String(d.dropFirst("Remove ".count)) } }
    /// Read only, never pressed. Off while a picture is still going up.
    func send() -> Bool? { var b: Bool?; inCard { e, r, t, _, _ in if r == kAXButtonRole, t.hasPrefix("Send") || t.hasPrefix("Submit") { b = get(e, kAXEnabledAttribute) as? Bool } }; return b }
    /// The app's own messages about files. Only lines with these words are printed, and toasts.
    func messages() {
        var seen: [String] = [], n = 0
        let signs = ["You can attach", "limit", "too large", "Try attaching", "Upload failed", "nsupported", "ouldn\u{2019}t", "ouldn't", "file is empty"]
        func walk(_ e: AXUIElement, _ toast: Bool) { n += 1; if n > 6000 { return }
            let t = toast || (get(e, "AXDOMClassList") as? [String] ?? []).contains { $0.lowercased().contains("toast") }
            for k in [kAXValueAttribute, kAXDescriptionAttribute, kAXTitleAttribute] { if let s = get(e, k) as? String, !s.isEmpty, s.count < 160, t || (nearby && signs.contains { s.contains($0) }), !seen.contains(s) { seen.append(s) } }
            for k in (get(e, kAXChildrenAttribute) as? [AXUIElement]) ?? [] { walk(k, t) } }
        // Near the box: the composer and what stands right above it
        var nearby = true
        if var e = box() { let w = frame(e).width; for _ in 0..<14 { guard let p = get(e, kAXParentAttribute) else { break }; let q = p as! AXUIElement, f = frame(q); if f.height > 640 || f.width > w + 220 { break }; e = q }; walk(e, false) }
        nearby = false; if let w = get(root, kAXFocusedWindowAttribute) { walk(w as! AXUIElement, false) }
        print("      the app says: \(seen.isEmpty ? "nothing I could find" : seen.joined(separator: " | "))")
    }

    /// What stands in the composer and on its buttons. Nothing outside it.
    func words() -> String { var w: [String] = []; inCard { e, _, t, _, _ in w.append(t); for k in [kAXValueAttribute as String, "AXPlaceholderValue"] { if let s = get(e, k) as? String { w.append(s) } } }; return w.filter { !$0.isEmpty }.joined(separator: " | ") }
    /// Which of these words of the app's own stand in the window, exactly so. Nothing else is kept or printed.
    func found(_ names: [String]) -> [String: AXUIElement] {
        var out: [String: AXUIElement] = [:], n = 0
        func walk(_ e: AXUIElement) { n += 1; if n > 8000 { return }; for k in [kAXDescriptionAttribute, kAXTitleAttribute, kAXValueAttribute] { if let s = get(e, k) as? String, names.contains(s), out[s] == nil { out[s] = e } }; for k in (get(e, kAXChildrenAttribute) as? [AXUIElement]) ?? [] { walk(k) } }
        if let w = get(root, kAXFocusedWindowAttribute) { walk(w as! AXUIElement) }; return out
    }
    boxSays = { String(words().prefix(40)) }
    // 0. An ordinary chat. ChatGPT remembers Chat or Work: looked at first, and put back at the end
    let first = words()
    if !first.contains("Ask ChatGPT") {
        var toggle = "not shown"
        if let g = found(["Composer mode"])["Composer mode"] { toggle = ((get(g, kAXChildrenAttribute) as? [AXUIElement]) ?? []).first { (get($0, kAXValueAttribute) as? Int) == 1 }.flatMap { c in [kAXTitleAttribute, kAXDescriptionAttribute].compactMap { get(c, $0) as? String }.first { !$0.isEmpty } } ?? "shown, nothing picked" }
        restore = first.contains("Codex") && toggle != "Work" ? "codex" : "work"
        print("      it opened in Work or Codex (Chat/Work switch: \(toggle)); the box says: \(first.prefix(60)). Put back to \(restore!) at the end")
        NSWorkspace.shared.open(URL(string: "codex://threads/new?mode=chat")!); ok("its own link opens an ordinary chat", until(12) { box() != nil && words().contains("Ask ChatGPT") } != nil); spin(1)
    }
    if !empty() { print("      something is already in the chat box. It is left alone"); bad += 1; finish() }
    key(to.newChat.0, to.newChat.1); spin(3); _ = until(8) { box() != nil }
    if !empty() { print("      something is already in the temporary chat. It is left alone"); bad += 1; finish() }

    // 1. Surely a new and ordinary ChatGPT chat? Otherwise nothing goes in
    let said = words(), win = window(), comp = card().map(frame) ?? .zero, gap = win.maxY - comp.maxY, marks = found(["Temporary chat", "Temporary Chat", "Composer mode"])
    print("      window \(Int(win.width))x\(Int(win.height)); composer \(Int(comp.width))x\(Int(comp.height)), \(Int(gap)) above the bottom; in it: \(said.prefix(300))")
    let ordinary = said.contains("Ask ChatGPT") && !["Codex", "Do anything", "Work with", "Work on"].contains { said.contains($0) }
    ok("an ordinary chat: the box says Ask ChatGPT, nothing about Codex or Work", ordinary)
    ok("a new one: the temporary chat's own heading, or the Chat/Work switch of an empty chat, is there", !marks.isEmpty, marks.keys.sorted().joined(separator: ", "))
    probe("empty, ChatGPT"); picture("empty")
    // Handful's own paste presses the app's Edit > Paste. Is it there? Looked at, not pressed
    var paste = false
    if let bar = get(root, kAXMenuBarAttribute) { func kids(_ e: AXUIElement) -> [AXUIElement] { get(e, kAXChildrenAttribute) as? [AXUIElement] ?? [] }
        paste = kids(bar as! AXUIElement).flatMap(kids).flatMap(kids).contains { get($0, kAXMenuItemCmdCharAttribute) as? String == "V" && get($0, kAXMenuItemCmdModifiersAttribute) as? Int == 0 } }
    ok("its menu has a Paste that Handful can press", paste)
    if !ordinary || marks.isEmpty { print("      not surely a new ordinary chat: nothing goes in"); finish() }

    // 2. The strip opens and closes again: the cursor stays
    key(kVK_ANSI_S, .maskAlternate); let s = until(3) { strip() != nil }; ok("⌥S opens the strip over ChatGPT", s != nil, ms(s))
    if let f = strip() { spin(0.4); print("      strip \(Int(f.width))x\(Int(f.height)) at \(Int(f.minX)),\(Int(f.minY)); composer at \(Int(comp.minX)),\(Int(comp.minY)); \(f.intersects(comp) ? "it covers the composer by \(Int(f.intersection(comp).height)) px" : "beside each other")"); picture("strip") }
    key(kVK_ANSI_S, .maskAlternate); ok("⌥S closes it, and the cursor is still in the box", until(3) { strip() == nil && box() != nil } != nil)

    // 3. ⌘K, for "another chat": only the kind of field the cursor lands in is looked at, never the list
    key(kVK_ANSI_K, .maskCommand); spin(1.2)
    if let f = get(root, kAXFocusedUIElementAttribute) { let e = f as! AXUIElement; print("      after ⌘K the cursor is in: \(get(e, kAXRoleAttribute) as? String ?? "?"), \(Int(frame(e).width)) wide, a search field: \((get(e, "AXPlaceholderValue") as? String ?? "").hasPrefix("Search")); Handful would see a message box: \(box() != nil)") }
    key(kVK_Escape); ok("Esc: back in the message box", until(3) { box() != nil && empty() } != nil)

    // The app's own link to a new chat, for ⌥⇧X: does it leave a draft alone, and what does it do to Chat or Work? A made-up line of text, no upload
    if empty() {
        let url = URL(string: "codex://threads/new?mode=chat")!, draft = "handful-check draft"
        func value() -> String { box().flatMap { get($0, kAXValueAttribute) as? String }?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "no box" }
        NSWorkspace.shared.open(url); spin(2.5); ok("the link codex://threads/new?mode=chat gives an empty chat with the cursor in its box", box() != nil && empty() && words().contains("Ask ChatGPT"))
        if box() != nil, empty() {
            NSPasteboard.general.clearContents(); NSPasteboard.general.setString(draft, forType: .string); key(kVK_ANSI_V, .maskCommand); spin(0.8)
            if value() == draft {
                NSWorkspace.shared.open(url); spin(2.5); let after = value()
                print("      FINDING: the link with a draft in the box: \(after == draft ? "the draft stays in the box" : after == "Ask ChatGPT" || after.isEmpty ? "an empty box" : "something else stands there")")
                if after != draft { key(kVK_ANSI_LeftBracket, .maskCommand); spin(1.5); print("      FINDING: back with ⌘[: the draft is \(value() == draft ? "still there" : "not in the box")") }
                if value() == draft { key(kVK_ANSI_A, .maskCommand); spin(0.2); key(kVK_Delete); spin(0.6); ok("the made-up draft is taken out again", empty()) }
                else { print("      the made-up line may still stand in a new chat of ChatGPT") }
            } else { print("      the made-up line did not go in: draft not tested") }
        }
        key(kVK_ANSI_N, .maskCommand); spin(2); _ = until(8) { box() != nil && !words().isEmpty }; print("      FINDING: a new chat with ⌘N after the link: it holds \(words().prefix(60))")
        key(to.newChat.0, to.newChat.1); spin(3); _ = until(8) { box() != nil }
        ok("back in an empty temporary chat", empty() && words().contains("Ask ChatGPT") && !found(["Temporary chat", "Temporary Chat", "Composer mode"]).isEmpty)
    }
    guard steps.contains("all"), bad == 0 else { finish() }

    // 4. Pick in the strip, copy, ⌘V
    func round(_ letters: [Int], _ want: [Int], _ n: String) -> Bool {
        let before = bad; NSPasteboard.general.clearContents(); key(kVK_ANSI_S, .maskAlternate); guard until(3, { strip() != nil }) != nil else { ok("\(n): the strip opens", false); return false }; spin(0.4)
        for l in letters { key(l); spin(0.15) }; key(kVK_ANSI_C, .maskCommand); ok("\(n): \(want.count) on the clipboard, strip closed", until(4) { files() == want.count && strip() == nil } != nil)
        ok("\(n): the cursor is still in the message box", until(3) { box() != nil } != nil); guard bad == before, spend(want.count) else { return false }
        let t = Date(); if n == "three-3" { calm(); ok("\(n): pasted by the app's own Edit > Paste, the way Handful does it (pressed by the test, not by Handful)", inFront() && Paster.paste(into: chat.processIdentifier)) } else { key(kVK_ANSI_V, .maskCommand) }; let v = until(15) { pictures().count >= want.count }; let up = v == nil ? nil : until(40) { send() == true }.map { _ in Date().timeIntervalSince(t) }; spin(0.6)
        let got = names(); ok("\(n): all \(want.count) arrive, in the picked order", got == want.map { "\(tag)-\($0).png" }, "\(got.joined(separator: ", ")); shown after \(ms(v)); Send ready after \(send() == nil ? "not seen" : ms(up))")
        ok("\(n): no file names typed into the box", empty() || (box().flatMap { get($0, kAXNumberOfCharactersAttribute) as? Int } ?? 0) <= 13); picture(n)
        if bad > before { probe(n); messages() }
        tidy(); ok("\(n): taken out again", until(4, empty) != nil); return bad == before
    }
    guard round([kVK_ANSI_A], [1], "one") else { finish() }
    for i in 1...3 { guard round([kVK_ANSI_D, kVK_ANSI_A, kVK_ANSI_S], [3, 1, 2], "three-\(i)") else { finish() } }

    // 5. Kinds, pasted as the files they are, the way Finder would: what does ChatGPT itself do with them?
    func raw(_ urls: [URL], _ n: String) {
        guard empty(), spend(urls.count) else { return }; Paster.write(urls); let t = Date(); key(kVK_ANSI_V, .maskCommand)
        let v = until(15) { pictures().count >= urls.count }; let up = until(25) { send() == true }.map { _ in Date().timeIntervalSince(t) }; spin(1.5)
        print("      \(n): put in \(urls.map { "\($0.lastPathComponent) (\((try? fm.attributesOfItem(atPath: $0.path)[.size] as? Int).flatMap { $0 }.map { "\($0 / 1024) KB" } ?? "?"))" }.joined(separator: ", "))")
        print("      \(n): in the box \(names().count): \(names().joined(separator: ", ")); shown after \(ms(v)); Send ready after \(send() == nil ? "not seen" : ms(up))")
        messages(); picture(n); probe(n); tidy(); ok("\(n): taken out again", until(4, empty) != nil)
    }
    let kinds = tmp.appendingPathComponent("kinds"); try! fm.createDirectory(at: kinds, withIntermediateDirectories: true)
    func file(_ n: String, _ d: Data) -> URL { SelfTest.file(kinds, "\(tag)-\(n)", d, age: 5, from: now) }
    let heic = NSMutableData()
    if let o = CGImageDestinationCreateWithData(heic, "public.heic" as CFString, 1, nil) { CGImageDestinationAddImage(o, NSBitmapImageRep(data: SelfTest.picture(1200, 800, hue: 0.8, text: "heic"))!.cgImage!, nil); CGImageDestinationFinalize(o) }
    raw([file("heic.heic", heic as Data), file("tall.png", SelfTest.picture(900, 30000, text: "tall")), file("wide.png", SelfTest.picture(12000, 700, text: "wide"))], "kinds")
    raw([file("big.png", SelfTest.picture(3000, 2700, noise: true))], "over-20mb")

    // 6. Drag the newest one from the strip into the chat
    if empty(), used < 15 {
        key(kVK_ANSI_S, .maskAlternate); _ = until(3) { strip() != nil }; spin(0.6)
        if let f = strip(), let b = box().map(frame), inFront(), spend(1) {
            let from = CGPoint(x: f.minX + 1 + 13 + 67, y: f.minY + 42 + 5 + 36), to = f.contains(CGPoint(x: b.midX, y: b.midY)) ? CGPoint(x: b.midX, y: f.minY - 60) : CGPoint(x: b.midX, y: b.midY)
            func mouse(_ t: CGEventType, _ p: CGPoint) { CGEvent(mouseEventSource: CGEventSource(stateID: .combinedSessionState), mouseType: t, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap) }
            calm(); mouse(.mouseMoved, from); spin(0.3); mouse(.leftMouseDown, from); spin(0.15)
            for i in 1...30 { let k = CGFloat(i) / 30; mouse(.leftMouseDragged, CGPoint(x: from.x + (to.x - from.x) * k, y: from.y + (to.y - from.y) * k)); spin(0.03) }
            spin(0.5); mouse(.leftMouseUp, to)
            let v = until(12) { pictures().count >= 1 }; spin(1); ok("dragged from the strip into the chat", names().map { ($0 as NSString).deletingPathExtension } == ["\(tag)-1"], "\(names().joined(separator: ", ")); \(ms(v)); the strip is \(strip() == nil ? "closed" : "still open")"); picture("drag")
            if strip() != nil { key(kVK_ANSI_S, .maskAlternate); spin(0.5) }
            tidy(); ok("drag: taken out again", until(4, empty) != nil)
        } else { ok("drag: the strip opens", false) }
    }
    print("      \(used) of 15 files used so far")
    finish()
}

if args[1] == "chatgpt" { chatgpt() }
round([kVK_ANSI_A], "one"); if empty() { round([kVK_ANSI_D, kVK_ANSI_A, kVK_ANSI_S], "three") }
finish()
