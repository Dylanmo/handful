import AppKit
import ApplicationServices
import Carbon.HIToolbox
import CoreAudio
import ImageIO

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
let targets = ["claude": Target(app: ChatApp.all[1]), "chatgpt": Target(app: ChatApp.all[2], newChat: (kVK_ANSI_N, [.maskCommand, .maskShift]), isPicture: { r, d, _ in r == kAXButtonRole && (d.hasPrefix("Remove handful-check") || d == "Remove image") }), "gemini": Target(app: ChatApp.all[3])]

/// A chat in a browser: ./any.sh web <folder>. gemini.google.com signed out, and a page of our own with a message box, in Chrome for Testing with a fresh profile.
/// The test copy copies, the test presses ⌘V and drags, just like a person. Never the real Chrome, nothing is signed in, no button of the page is pressed.
func webTest(_ out: String, _ copy: String) -> Never {
    let fm = FileManager.default, tmp = fm.temporaryDirectory.appendingPathComponent("handful-web-\(getpid())"), saved = tmp.appendingPathComponent("saved"), profile = tmp.appendingPathComponent("profile")
    try! fm.createDirectory(at: saved, withIntermediateDirectories: true)
    let chrome = URL(fileURLWithPath: ProcessInfo.processInfo.environment["PW_CHROME"] ?? NSHomeDirectory() + "/.claude/tools/Chrome for Testing.app/Contents/MacOS/Google Chrome for Testing")
    let app = chrome.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    guard Bundle(url: app)?.bundleIdentifier == "com.google.chrome.for.testing" else { print("Chrome for Testing is not here, nothing tested"); exit(3) }
    // No more test browsers than the Mac can take: 8 by day, 5 from 23:30 to 08:30
    let count = Process(), pipe = Pipe(); count.executableURL = URL(fileURLWithPath: "/bin/zsh"); count.standardOutput = pipe
    count.arguments = ["-c", "ps -axo command= | grep -E '^/([^ ]| [^-])*/((chrome-headless-shell|Google Chrome for Testing)( -|$)|(Google Chrome|Chromium) .*--headless)' | grep -v -e '--type=' | wc -l"]
    try! count.run(); let running = Int(String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)) ?? 99
    let time = Calendar.current.dateComponents([.hour, .minute], from: Date()), minute = time.hour! * 60 + time.minute!, most = minute >= 23 * 60 + 30 || minute < 8 * 60 + 30 ? 5 : 8
    guard running < most else { print("\(running) test browsers run already, the most is \(most): nothing tested"); exit(3) }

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
    func calm() { if micBusy() { print("a microphone came on, stopped here"); bad += 1; finish() } }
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
    func compare(_ n: String, _ s: CGRect, _ b: CGRect) { let c = s.intersection(b); print("      \(n): strip \(Int(s.width))x\(Int(s.height)) at \(Int(s.minX)),\(Int(s.minY)); typing area \(Int(b.width))x\(Int(b.height)) at \(Int(b.minX)),\(Int(b.minY)); \(c.isNull ? "the strip does not cover it, \(Int(s.minY - b.maxY)) points between them" : "THE STRIP COVERS \(Int(c.height)) of its \(Int(b.height)) points")") }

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
var chat: NSRunningApplication!, pid: pid_t = 0, enhanced = false, restore: String?
func inFront() -> Bool { NSWorkspace.shared.frontmostApplication?.processIdentifier == chat?.processIdentifier }
func finish() -> Never {
    if let m = restore { NSWorkspace.shared.open(URL(string: "codex://threads/new?mode=\(m)")!); spin(3); print("      ChatGPT put back to \(m) mode") }
    if enhanced, had != nil { AXUIElementSetAttributeValue(AXUIElementCreateApplication(chat.processIdentifier), "AXEnhancedUserInterface" as CFString, kCFBooleanFalse) }
    if pid != 0 { kill(pid, SIGTERM) }; Paster.restore(clip); CGWarpMouseCursorPosition(CGPoint(x: mouse.x, y: top - mouse.y))
    if had == nil { chat?.terminate() }; before?.activate()       // opened by this test: closed again. Never one that was already open
    print((try? String(contentsOf: tmp.appendingPathComponent("said.txt"), encoding: .utf8)) ?? "Handful said nothing"); try? fm.removeItem(at: tmp)
    print(bad == 0 ? "ALL PASS" : "\(bad) FAILED"); exit(bad == 0 ? 0 : 1)
}
func calm() { if micBusy() { print("a microphone came on, stopped here"); bad += 1; finish() } }
/// Keys only while the right app is in front. Return is not in here on purpose: nothing may be sent.
func key(_ c: Int, _ f: CGEventFlags = []) { guard c != kVK_Return, c != kVK_ANSI_KeypadEnter else { fatalError("never Return") }; calm(); guard inFront() else { print("      \(to.app.name) is not in front, key left out"); bad += 1; return }
    for d in [true, false] { let e = CGEvent(keyboardEventSource: CGEventSource(stateID: .combinedSessionState), virtualKey: CGKeyCode(c), keyDown: d); e?.flags = f; e?.post(tap: .cghidEventTap) } }

// 0. The app, in front
let c = NSWorkspace.OpenConfiguration(); c.activates = true; NSWorkspace.shared.openApplication(at: NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle)!, configuration: c) { _, _ in }
let up = until(25) { chat = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first; return chat != nil && inFront() }; ok("\(to.app.name) comes to the front", up != nil, ms(up)); if up == nil { finish() }
let root = AXUIElementCreateApplication(chat.processIdentifier); AXUIElementSetMessagingTimeout(root, 2); AXUIElementSetAttributeValue(root, "AXManualAccessibility" as CFString, kCFBooleanTrue)
func get(_ e: AXUIElement, _ k: String) -> CFTypeRef? { var v: CFTypeRef?; AXUIElementCopyAttributeValue(e, k as CFString, &v); return v }
func frame(_ e: AXUIElement) -> CGRect { var a = CGPoint.zero, b = CGSize.zero; if let p = get(e, kAXPositionAttribute), let s = get(e, kAXSizeAttribute) { AXValueGetValue(p as! AXValue, .cgPoint, &a); AXValueGetValue(s as! AXValue, .cgSize, &b) }; return CGRect(origin: a, size: b) }
/// The text box with the cursor in it. Nothing else of the app is searched.
func box() -> AXUIElement? { guard let f = get(root, kAXFocusedUIElementAttribute) else { return nil }; let e = f as! AXUIElement; return ChatBox.stands(in: get(e, kAXRoleAttribute) as? String, get(e, "AXDOMClassList") as? [String] ?? [], frame(e).size) ? e : nil }
/// Handful's own check, the one it runs right before it pastes: does it find the cursor in ChatGPT's message box?
func gptWake() {
    var answer: Bool?; let t = Date(); ChatBox().typing(chat.processIdentifier, bundle, seconds: 8) { answer = $0 }
    _ = until(12) { answer != nil }; enhanced = true
    if answer == true { print("      FINDING: Handful's own check finds the cursor in ChatGPT's message box, after \(ms(Date().timeIntervalSince(t)))"); return }
    let windows = get(root, kAXWindowsAttribute) as? [AXUIElement] ?? [], cursor = get(root, kAXFocusedUIElementAttribute).map { get($0 as! AXUIElement, kAXRoleAttribute) as? String ?? "?" } ?? "none"
    print("      FINDING: Handful's own check does not find it. \(windows.count) window(s) \(windows.map { "\(Int(frame($0).width))x\(Int(frame($0).height))" }.joined(separator: " ")), cursor in: \(cursor)")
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

spin(args[1] == "chatgpt" && had == nil ? 7 : 1); key(to.newChat.0, to.newChat.1); if args[1] == "chatgpt" { gptWake() }; let ready = until(12) { box() != nil }; ok("a new chat, with the cursor in its message box", ready != nil, ms(ready)); if ready == nil { if args[1] == "chatgpt", let f = get(root, kAXFocusedUIElementAttribute) { let e = f as! AXUIElement; print("      the cursor is in: \(get(e, kAXRoleAttribute) as? String ?? "?") .\((get(e, "AXDOMClassList") as? [String] ?? []).joined(separator: ".")) \(Int(frame(e).width))x\(Int(frame(e).height))") }; print("      signed out, or another screen? Nothing tried"); finish() }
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
    guard steps.contains("all"), bad == 0 else { if bad == 0 { link() }; finish() }

    /// A new ordinary chat without any permission, for ⌥⇧X: the app's own link. Only tried when the box already says Ask ChatGPT, so it switches nothing.
    func link() {
        NSWorkspace.shared.open(URL(string: "codex://threads/new?mode=chat")!); spin(2.5)
        var w: [String] = []; inCard { e, _, t, _, _ in w.append(t); for k in [kAXValueAttribute as String, "AXPlaceholderValue"] { if let s = get(e, k) as? String { w.append(s) } } }
        ok("the link codex://threads/new?mode=chat opens a new empty chat with the cursor in its box", box() != nil && empty() && w.joined().contains("Ask ChatGPT") )
    }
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
            let v = until(12) { pictures().count >= 1 }; spin(1); ok("dragged from the strip into the chat", names() == ["\(tag)-1.png"], "\(names().joined(separator: ", ")); \(ms(v)); the strip is \(strip() == nil ? "closed" : "still open")"); picture("drag")
            if strip() != nil { key(kVK_ANSI_S, .maskAlternate); spin(0.5) }
            tidy(); ok("drag: taken out again", until(4, empty) != nil)
        } else { ok("drag: the strip opens", false) }
    }
    print("      \(used) of 15 files used so far")
    if empty() { link() }
    finish()
}

if args[1] == "chatgpt" { chatgpt() }
round([kVK_ANSI_A], "one"); if empty() { round([kVK_ANSI_D, kVK_ANSI_A, kVK_ANSI_S], "three") }
finish()
