import AppKit
import ApplicationServices
import Carbon.HIToolbox
import CoreAudio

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
let targets = ["claude": Target(app: ChatApp.all[1]), "chatgpt": Target(app: ChatApp.all[2]), "gemini": Target(app: ChatApp.all[3])]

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

    let how = NSWorkspace.OpenConfiguration(); how.activates = true; how.createsNewApplicationInstance = true
    how.arguments = ["--user-data-dir=\(profile.path)", "--no-first-run", "--no-default-browser-check", "--use-mock-keychain", "--password-store=basic", "--force-renderer-accessibility", "--lang=en-GB", "--window-size=1440,900", "--window-position=40,40", "https://gemini.google.com/app", page.absoluteString]      // two tabs
    calm(); NSWorkspace.shared.openApplication(at: app, configuration: how) { a, _ in DispatchQueue.main.async { chat = a } }
    let up = until(25, inFront); ok("Chrome for Testing comes to the front", up != nil, ms(up)); if up == nil { finish() }
    let root = AXUIElementCreateApplication(chat!.processIdentifier); AXUIElementSetMessagingTimeout(root, 2)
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
    let ready = until(30) { box() != nil && title().contains("Gemini") }
    ok("gemini.google.com, signed out: a new chat opens with the cursor in its message box", ready != nil, ms(ready))
    openCopy(); _ = until(6) { copyPid = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle(path: copy)?.bundleIdentifier ?? "").first?.processIdentifier ?? 0; return copyPid != 0 }; ok("the test copy runs", copyPid != 0); if copyPid == 0 { finish() }; spin(1)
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
    key(kVK_ANSI_2, .maskCommand)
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
var chat: NSRunningApplication!, pid: pid_t = 0
func inFront() -> Bool { NSWorkspace.shared.frontmostApplication?.processIdentifier == chat?.processIdentifier }
func finish() -> Never {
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

spin(1); key(to.newChat.0, to.newChat.1); let ready = until(12) { box() != nil }; ok("a new chat, with the cursor in its message box", ready != nil, ms(ready)); if ready == nil { print("      signed out, or another screen? Nothing tried"); finish() }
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
round([kVK_ANSI_A], "one"); if empty() { round([kVK_ANSI_D, kVK_ANSI_A, kVK_ANSI_S], "three") }
finish()
