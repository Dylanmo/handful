import AppKit
import ApplicationServices
import Carbon.HIToolbox
import CoreAudio

// Tests the installed Handful, with its own macOS permission, on the real T3. This tool is only the hands and eyes: it presses keys, moves the mouse and looks at what happened.
// Handful runs with sample pictures and its own settings (--demo). Return is never pressed, so nothing can be sent. The samples are taken out of the chat again.
// Run only when nobody uses the Mac or speaks to it, and T3 is in front. It borrows mouse, keys and clipboard for about 25 seconds.
setbuf(stdout, nil)
var bad = 0
func ok(_ n: String, _ c: Bool, _ more: String = "") { print((c ? "PASS " : "FAIL ") + n + (more.isEmpty ? "" : "  [\(more)]")); if !c { bad += 1; print("      \(lost()), load \(load()), keys that Handful saw \(arrived().suffix(4))") } }
func load() -> Int { var l = [0.0]; getloadavg(&l, 1); return Int(l[0]) }
var windowed = false     // with a window of its own this test has to answer macOS like any other app
func spin(_ s: Double) { let end = Date().addingTimeInterval(s); if !windowed { return RunLoop.main.run(until: end) }; while let e = NSApp.nextEvent(matching: .any, until: end, inMode: .default, dequeue: true) { NSApp.sendEvent(e) } }
func until(_ s: Double, _ c: () -> Bool) -> Double? { let t = Date(); while Date().timeIntervalSince(t) < s { if c() { return Date().timeIntervalSince(t) }; spin(0.04) }; return nil }
func ms(_ t: Double?) -> String { t.map { "\(Int($0 * 1000)) ms" } ?? "never" }
func sh(_ p: String, _ a: [String]) { let q = Process(); q.launchPath = p; q.arguments = a; try? q.run(); q.waitUntilExit() }

/// Is any app listening to a microphone? Someone who dictates types nothing, so the Mac looks unused, and dictation apps take Esc as "throw this recording away".
/// On 30 Dec 2026 this test cancelled two dictations that way. So: no key and no click while a microphone is in use.
func micBusy() -> Bool {
    func ask<T>(_ id: AudioObjectID, _ sel: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope, _ empty: T, _ n: Int) -> [T] {
        var a = AudioObjectPropertyAddress(mSelector: sel, mScope: scope, mElement: kAudioObjectPropertyElementMain), size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &a, 0, nil, &size) == noErr, size > 0 else { return [] }
        var v = [T](repeating: empty, count: n > 0 ? n : Int(size) / MemoryLayout<T>.size); size = UInt32(v.count * MemoryLayout<T>.size)
        return AudioObjectGetPropertyData(id, &a, 0, nil, &size, &v) == noErr ? v : [] }
    func size(_ id: AudioObjectID) -> UInt32 { var a = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams, mScope: kAudioObjectPropertyScopeInput, mElement: kAudioObjectPropertyElementMain), n: UInt32 = 0; AudioObjectGetPropertyDataSize(id, &a, 0, nil, &n); return n }
    return ask(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDevices, kAudioObjectPropertyScopeGlobal, AudioObjectID(0), 0).contains { d in
        size(d) > 0 && (ask(d, kAudioDevicePropertyDeviceIsRunningSomewhere, kAudioObjectPropertyScopeGlobal, UInt32(0), 1).first ?? 0) != 0 }
}
/// Is macOS asking something, like a permission? On 31 Dec 2026 the mouse of this test landed on such a question. The answer is the user's, so then no key and no click at all.
func asking() -> Bool { ((CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]]) ?? []).contains { ["UserNotificationCenter", "SecurityAgent", "universalAccessAuthWarn", "CoreServicesUIAgent", "coreautha", "LocalAuthenticationRemoteService"].contains($0[kCGWindowOwnerName as String] as? String ?? "") && (($0[kCGWindowBounds as String] as? NSDictionary)?["Height"] as? Double ?? 0) > 60 } }
/// Why nothing may be touched now. Nil: go ahead.
func hands() -> String? { micBusy() ? "a microphone is in use" : asking() ? "macOS asks something, only the user may answer" : nil }
if CommandLine.arguments.contains("--mic") { let w = hands(); print(w ?? "free"); exit(w == nil ? 0 : 1) }
if let w = hands() { print("\(w), nothing tested"); exit(3) }

let out = CommandLine.arguments[1], bundle = CommandLine.arguments[2], fm = FileManager.default, tmp = fm.temporaryDirectory.appendingPathComponent("handful-live-\(getpid())"), saved = tmp.appendingPathComponent("saved")
guard let t3 = NSWorkspace.shared.frontmostApplication, t3.bundleIdentifier == App.t3 else { print("T3 is not in front, nothing tested"); exit(3) }
guard Access.may(App.t3) else { print("no permission for this test tool"); exit(3) }
try! fm.createDirectory(at: saved, withIntermediateDirectories: true)
let tag = "handful-check", now = Date(), sizes = [(1120, 600), (390, 780), (390, 780), (1280, 800)]
for (i, v) in sizes.enumerated() { _ = SelfTest.file(saved, "\(tag)-\(i + 1).png", SelfTest.picture(v.0, v.1, hue: CGFloat(i) / 4, text: "\(i + 1)"), age: Double(i) * 400 + 60, from: now) }

let root = AXUIElementCreateApplication(t3.processIdentifier); AXUIElementSetMessagingTimeout(root, 2)
func get(_ e: AXUIElement, _ k: String) -> CFTypeRef? { var v: CFTypeRef?; AXUIElementCopyAttributeValue(e, k as CFString, &v); return v }
var also: [String] = []      // a sample that came in through the clipboard gets its name from Handful
/// Only buttons about our own samples. Other names are not printed or kept.
func removers() -> [AXUIElement] {
    guard let w = get(root, kAXMainWindowAttribute) else { return [] }; var found: [AXUIElement] = [], n = 0
    func walk(_ e: AXUIElement) { n += 1; if n > 20000 { return }
        if get(e, kAXRoleAttribute) as? String == kAXButtonRole { for k in [kAXDescriptionAttribute, kAXTitleAttribute] { if let s = get(e, k) as? String, s.hasPrefix("Remove \(tag)") || also.contains(where: { s.hasPrefix("Remove \($0)") }) { found.append(e); break } } }
        for c in (get(e, kAXChildrenAttribute) as? [AXUIElement]) ?? [] { walk(c) } }
    walk(w as! AXUIElement); return found
}
func tidyChat() { for _ in 0..<6 { let r = removers(); if r.isEmpty { return }; AXUIElementPerformAction(r[0], kAXPressAction as CFString); spin(0.35) } }
func calm() { if let w = hands() { print("\(w), stopped here"); bad += 1; tidyChat(); finish() } }
func key(_ c: Int, _ f: CGEventFlags = []) { calm(); for d in [true, false] { let e = CGEvent(keyboardEventSource: CGEventSource(stateID: .combinedSessionState), virtualKey: CGKeyCode(c), keyDown: d); e?.flags = f; e?.setIntegerValueField(.eventSourceUserData, value: mark); e?.post(tap: .cghidEventTap) }; pressed += 1; keyAt = Date() }
/// Every key of this test carries a mark, so the Mac can tell us whether it got through. A key that somebody else presses has no mark and is not looked at.
let mark: Int64 = 0x48414E44; var pressed = 0, passed = 0, keyAt = Date()
/// Said with a failure: was the key lost before Handful could see it?
func lost() -> String { spin(0.2); return pressed == passed ? "the Mac passed all \(pressed) keys on" : "LOST KEY: the Mac passed on \(passed) of \(pressed) keys" }
let top = NSScreen.screens[0].frame.maxY, mouse = NSEvent.mouseLocation
func click(_ p: CGPoint, _ n: Int) { calm(); CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap); spin(0.12)
    for k in 1...n { for t in [CGEventType.leftMouseDown, .leftMouseUp] { let e = CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: p, mouseButton: .left); e?.setIntegerValueField(.mouseEventClickState, value: Int64(k)); e?.post(tap: .cghidEventTap) }; spin(0.06) } }

// Handful's own windows, seen from outside. Counted from the top of the screen.
sh("/usr/bin/open", ["-n", "-g", bundle, "--args", "--demo", tmp.path])
func copies() -> [NSRunningApplication] { NSRunningApplication.runningApplications(withBundleIdentifier: Bundle(path: bundle)?.bundleIdentifier ?? "") }
func real(_ u: URL) -> String { u.resolvingSymlinksInPath().path }
var pid: pid_t = 0; _ = until(5) { pid = copies().first { $0.bundleURL.map(real) == real(URL(fileURLWithPath: bundle)) }?.processIdentifier ?? 0; return pid != 0 }; spin(1)
// The installed Handful has the same id. On 31 Dec 2026 a test took the wrong one, and its own copy stayed open for two hours.
if pid == 0 || until(5, { copies().count == 1 }) == nil { if pid != 0 { kill(pid, SIGTERM) }; print("a second Handful is open or the copy did not start, nothing tested"); exit(3) }
func windows() -> [CGRect] { ((CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]]) ?? []).filter { $0[kCGWindowOwnerPID as String] as? pid_t == pid && ($0[kCGWindowBounds as String] as? NSDictionary) != nil }.compactMap { CGRect(dictionaryRepresentation: $0[kCGWindowBounds as String] as! NSDictionary) }.filter { $0.height > 60 } }
func strip() -> CGRect? { windows().first { $0.height == Strip.height && $0.width >= 280 } }
func peek() -> Bool { windows().contains { $0.height > 160 } }
func shoot(_ name: String) { guard let f = strip() else { return }; sh("/usr/sbin/screencapture", ["-x", "-R", "\(Int(f.minX - 40)),\(Int(f.minY - 40)),\(Int(f.width + 80)),\(Int(f.height + 130))", "\(out)/\(name).png"]) }
/// Middle of sample i in the strip: the first two are a group, then the other two.
func spot(_ i: Int, used: [Int] = []) -> CGPoint? { guard let f = strip() else { return nil }; var x = f.minX + 14
    for k in 0..<i { x += Card.shape(NSSize(width: sizes[k].0, height: sizes[k].1), used: used.contains(k)).width + (k == firstGroup - 1 ? 18 : 9) }
    return CGPoint(x: x + Card.shape(NSSize(width: sizes[i].0, height: sizes[i].1), used: used.contains(i)).width / 2, y: f.minY + 42 + 5 + 36) }
let firstGroup = Store.groups(sizes.indices.map { Shot(url: tmp, date: now.addingTimeInterval(-Double($0) * 400 - 60), bytes: 1, fromClipboard: false) }, now: now)[0].shots.count
let folder = tmp.appendingPathComponent("base/Clipboard"); func caught() -> Int { (try? fm.contentsOfDirectory(atPath: folder.path).count) ?? 0 }
func inFront() -> Bool { NSWorkspace.shared.frontmostApplication?.processIdentifier == t3.processIdentifier }

let clip = Paster.snapshot(), kinds = (NSPasteboard.general.types ?? []).map(\.rawValue)
func finish() -> Never {
    if pid != 0 { kill(pid, SIGTERM) }; CGWarpMouseCursorPosition(CGPoint(x: mouse.x, y: top - mouse.y))
    print((try? String(contentsOf: tmp.appendingPathComponent("said.txt"), encoding: .utf8)) ?? "Handful said nothing"); try? fm.removeItem(at: tmp)
    print(bad == 0 ? "ALL PASS" : "\(bad) FAILED"); exit(bad == 0 ? 0 : 1)
}
ok("Handful runs", pid != 0); ok("no sample in the chat before we start", removers().isEmpty); if bad > 0 { finish() }

func arrived() -> [String] { ((try? String(contentsOf: tmp.appendingPathComponent("keys.txt"), encoding: .utf8)) ?? "").split(separator: " ").map(String.init) }
/// Two pairs of eyes on Esc: one before every key filter on this Mac, one after all of them. Other keys are not looked at.
var early = 0, late = 0
func eye(_ place: CGEventTapPlacement, _ tap: CGEventTapLocation, _ c: @escaping CGEventTapCallBack) { if let t = CGEvent.tapCreate(tap: tap, place: place, options: .listenOnly, eventsOfInterest: 1 << CGEventType.keyDown.rawValue, callback: c, userInfo: nil) { CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, t, 0), .commonModes); CGEvent.tapEnable(tap: t, enable: true) } else { print("      no tap") } }
eye(.headInsertEventTap, .cghidEventTap) { _, _, e, _ in if e.getIntegerValueField(.eventSourceUserData) == mark { passed += 1 }; if e.getIntegerValueField(.keyboardEventKeycode) == 53 { early += 1 }; return Unmanaged.passUnretained(e) }
eye(.tailAppendEventTap, .cgAnnotatedSessionEventTap) { _, _, e, _ in if e.getIntegerValueField(.keyboardEventKeycode) == 53 { late += 1 }; return Unmanaged.passUnretained(e) }
/// Esc only while the strip is there: in T3 itself it could stop a running answer.
func esc() { if strip() != nil, inFront() { key(kVK_Escape) } }
if CommandLine.arguments.contains("esc") {
    key(kVK_ANSI_S, .maskAlternate); _ = until(2) { strip() != nil }; spin(0.5)
    esc(); let a = until(1.5) { strip() == nil }; print("Esc without preview: strip closed \(ms(a)); Esc before the filters \(early), after them \(late), in Handful \(arrived().filter { $0 == "53" }.count); all keys in Handful \(arrived())")
    if strip() == nil { key(kVK_ANSI_S, .maskAlternate); _ = until(2) { strip() != nil }; spin(0.4) }
    if strip() != nil { key(kVK_Space); let p = until(2, peek); spin(0.3); esc(); let q = until(1.5) { !peek() }; print("Esc with preview: preview opened \(ms(p)), closed \(ms(q)); before \(early), after \(late), in Handful \(arrived().filter { $0 == "53" }.count); all \(arrived())") }
    if strip() != nil, inFront(), arrived().contains("49") { key(kVK_ANSI_W, .maskCommand); ok("Command W closes", until(1.5) { strip() == nil } != nil) }
    finish()
}

// 1. Opening, and standing on the message box
key(kVK_ANSI_S, .maskAlternate); ok("⌥S opens the strip over T3", { let t = until(2) { strip() != nil }; print("     ", ms(t)); return t != nil }()); ok("T3 stays the app in front", inFront())
let chat = ChatBox(); var box: NSRect?; chat.find(t3.processIdentifier, seconds: 5) { box = $0?.box }; _ = until(6) { box != nil }
func onIt() -> Bool { guard let b = box, let s = strip() else { return false }; let d = App.dock(b); return abs(s.minX - d.minX) < 1.5 && abs(s.width - d.width) < 1.5 && abs((top - s.maxY) - d.minY) < 1.5 }
let t2 = until(5, onIt); ok("it stands exactly on the message box, 22 px in", t2 != nil, ms(t2)); spin(0.4); shoot("1-open")

let only = CommandLine.arguments.contains("new") || CommandLine.arguments.contains("boxes")     // a short round: just the steps 9 and 10
if only { key(kVK_ANSI_S, .maskAlternate); _ = until(2) { strip() == nil } } else {
// 2. Keys go to the strip
key(kVK_ANSI_S); spin(0.15); key(kVK_ANSI_D); spin(0.3); shoot("2-picked"); key(kVK_Delete); spin(0.2)
key(kVK_Space); ok("Space looks closer", until(2, peek) != nil); spin(0.2)
esc(); let e1 = until(2) { !peek() }; ok("Esc closes the preview, not the strip", e1 != nil && strip() != nil, ms(e1))
esc(); let e2 = until(2) { strip() == nil }; ok("Esc again closes the strip", e2 != nil, ms(e2)); if strip() != nil { key(kVK_ANSI_S, .maskAlternate); spin(0.4) }

// 3. Again: right from the first moment
key(kVK_ANSI_S, .maskAlternate); let t3b = until(2) { strip() != nil }; ok("the second time it is in place at once", onIt(), ms(t3b)); spin(0.5)

// 4. One picked, then a double-click on another: both go into the chat
if let a = spot(1), let b = spot(3), inFront() {
    click(a, 1); spin(0.5); shoot("3-one-picked"); click(b, 2); let t = until(5) { removers().count >= 2 }
    ok("double-click adds it to the chat, with the one already picked", removers().count == 2, t.map { ms($0) } ?? "found \(removers().count)"); ok("the strip is gone", strip() == nil)
    spin(1.8); ok("your clipboard is back", clip.isEmpty || (NSPasteboard.general.types ?? []).map(\.rawValue).sorted() == kinds.sorted())
} else { ok("double-click could be tried", false) }
tidyChat(); ok("samples removed again", removers().isEmpty)

// 5. Double-click alone
if inFront() { key(kVK_ANSI_S, .maskAlternate); _ = until(2) { strip() != nil }; spin(0.4); if let b = spot(0) { click(b, 2); let t = until(5) { removers().count >= 1 }; ok("double-click on one adds just that one", removers().count == 1, ms(t)) }; spin(1.6); tidyChat() }

// 6. The newest, without the strip
if inFront() { key(kVK_ANSI_S, [.maskAlternate, .maskShift]); let t = until(5) { removers().count >= 1 }; ok("⌥⇧S adds the newest", removers().count == 1, ms(t)); spin(1.8); tidyChat(); ok("removed again", removers().isEmpty) }

// 7. A screenshot on the clipboard is caught
let had = caught()
NSPasteboard.general.clearContents(); NSPasteboard.general.setData(SelfTest.picture(640, 400, text: "clip"), forType: .png)
ok("a clipboard screenshot is caught", until(4) { caught() == had + 1 } != nil); spin(1)

// 8. A screenshot, and ⌥⇧S in the same moment: that one goes in, not the one before it
if inFront() {
    let before = Set((try? fm.contentsOfDirectory(atPath: folder.path)) ?? [])
    NSPasteboard.general.clearContents(); NSPasteboard.general.setData(SelfTest.picture(700, 300, text: "new"), forType: .png); key(kVK_ANSI_S, [.maskAlternate, .maskShift])
    _ = until(2) { caught() > before.count }; also = ((try? fm.contentsOfDirectory(atPath: folder.path)) ?? []).filter { !before.contains($0) }
    let t = until(5) { removers().count >= 1 }; ok("⌥⇧S right after a screenshot adds that one", also.count == 1 && removers().count == 1 && !removers().contains { ((get($0, kAXDescriptionAttribute) as? String) ?? (get($0, kAXTitleAttribute) as? String) ?? "").hasPrefix("Remove \(tag)") }, ms(t))
    spin(1.8); ok("and it is still on the clipboard", NSPasteboard.general.data(forType: .png) != nil && NSPasteboard.general.types?.contains(.fileURL) != true); tidyChat(); ok("removed again too", removers().isEmpty)
}
}

// 9. Boxes: look closer, drag over the picture, and the button under it. The strip must not close from a click outside it
func drag(_ a: CGPoint, _ b: CGPoint) { calm()
    func post(_ t: CGEventType, _ p: CGPoint) { CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap); spin(0.04) }
    post(.mouseMoved, a); spin(0.1); post(.leftMouseDown, a); for i in 1...8 { post(.leftMouseDragged, CGPoint(x: a.x + (b.x - a.x) * Double(i) / 8, y: a.y + (b.y - a.y) * Double(i) / 8)) }; post(.leftMouseUp, b) }
/// Only Handful's own window, nothing of T3 behind it.
func own(_ name: String) { let l = ((CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]]) ?? []).first { $0[kCGWindowOwnerPID as String] as? pid_t == pid && (CGRect(dictionaryRepresentation: $0[kCGWindowBounds as String] as! NSDictionary)?.height ?? 0) > 160 }
    if let n = l?[kCGWindowNumber as String] as? Int { sh("/usr/sbin/screencapture", ["-x", "-o", "-l", "\(n)", "\(out)/\(name).png"]) } }
for turn in 1...(CommandLine.arguments.contains("boxes") ? 12 : 1) where inFront() {
    also = ((try? fm.contentsOfDirectory(atPath: folder.path)) ?? []).map { ($0 as NSString).deletingPathExtension }; key(kVK_ANSI_S, .maskAlternate); _ = until(2) { strip() != nil }; spin(0.5); shoot("4-used-are-small")
    spin(0.1); if !peek() { key(kVK_Space) }; let seen = until(2, peek); spin(0.3)
    if let q = windows().first(where: { $0.height > 160 }) {
        own("5-before-\(turn)"); let still = peek()
        drag(CGPoint(x: q.midX - 60, y: q.minY + q.height * 0.35), CGPoint(x: q.midX + 60, y: q.minY + q.height * 0.55)); spin(0.3)
        ok("drawing a box keeps the strip and the big picture open", strip() != nil && peek() && inFront(), "strip \(strip() != nil), picture \(peek()), T3 in front \(inFront()); picture came after \(ms(seen)), there before the drag \(still)")
        own("5-box-\(turn)"); if strip() == nil { continue }
        click(CGPoint(x: q.maxX - 60, y: q.maxY - 25), 1); let t = until(5) { removers().count >= 1 }
        let marked = ((try? fm.contentsOfDirectory(atPath: tmp.appendingPathComponent("cache").path)) ?? []).filter { $0.hasSuffix("(1 box).png") }
        ok("the button adds it with its box", removers().count == 1 && !marked.isEmpty && strip() == nil, ms(t)); spin(1.8); also += marked.map { ($0 as NSString).deletingPathExtension }; tidyChat(); ok("removed again, with the box", removers().isEmpty)
    } else { ok("the big picture opened", false); if strip() != nil { key(kVK_ANSI_S, .maskAlternate); spin(0.4) } }
}
if CommandLine.arguments.contains("boxes") { Paster.restore(clip); finish() }

// 10. ⌥⇧S from another app. That app is this test: a small window of its own. Then again with T3 hidden, and with its window in the Dock
if inFront() {
    let me = NSApplication.shared; me.setActivationPolicy(.regular); me.finishLaunching(); windowed = true; var made = 0
    let w = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 420, height: 260), styleMask: [.titled], backing: .buffered, defer: false); w.title = "Handful test"; w.isReleasedWhenClosed = false
    let page = get(root, kAXMainWindowAttribute) as! AXUIElement, full = get(page, "AXFullScreen") as? Bool == true; print("      T3 is \(full ? "full screen" : "a normal window")")
    func small() -> Bool { get(page, kAXMinimizedAttribute) as? Bool == true }
    func from(_ how: String, shots: Int, _ away: () -> Void) {
        guard inFront() else { return ok("T3 in front before: \(how)", false) }
        let before = Set((try? fm.contentsOfDirectory(atPath: folder.path)) ?? [])
        w.makeKeyAndOrderFront(nil); me.activate(ignoringOtherApps: true); let a = until(3) { NSWorkspace.shared.frontmostApplication?.processIdentifier == getpid() }; ok("another app is in front, \(how)", a != nil, ms(a)); if a == nil { return }
        away(); spin(0.6)
        for i in 1...shots { made += 1; NSPasteboard.general.clearContents(); NSPasteboard.general.setData(SelfTest.picture(500 + made, 300, text: "\(made)"), forType: .png); _ = until(2) { caught() == before.count + i }; spin(1.1) }
        also = ((try? fm.contentsOfDirectory(atPath: folder.path)) ?? []).filter { !before.contains($0) }; key(kVK_ANSI_S, [.maskAlternate, .maskShift])
        let f = until(4, inFront); ok("⌥⇧S brings T3 to the front, \(how)", f != nil && !small(), ms(f)); let t = until(8) { removers().count >= shots }; spin(0.5)
        ok("with \(shots == 1 ? "the new screenshot" : "both new screenshots") in the chat", also.count == shots && removers().count == shots, "\(ms(t)), \(also.count) taken, \(removers().count) in the chat"); spin(1.8); ok("and your clipboard is back", NSPasteboard.general.types?.contains(.fileURL) != true)
        t3.unhide(); if small() { AXUIElementSetAttributeValue(page, kAXMinimizedAttribute as CFString, kCFBooleanFalse); spin(0.6) }; if !inFront() { t3.activate(); _ = until(2, inFront) }      // whatever happened, T3 is back
        tidyChat(); ok("removed again as well", removers().isEmpty)
    }
    from("T3 behind it", shots: 2) {}
    if !full { from("T3 hidden", shots: 1) { t3.hide() }; from("T3 in the Dock", shots: 1) { AXUIElementSetAttributeValue(page, kAXMinimizedAttribute as CFString, kCFBooleanTrue) } }
    // 11. ⌥X: one key, drag an area, and it is in the chat. The area is inside the window of this test
    if (try? String(contentsOfFile: "build/status.txt", encoding: .utf8))?.contains("may take a screenshot: true") != true { print("SKIP ⌥X: macOS has no OK for it yet") }
    else if inFront() {
        for _ in 1...(CommandLine.arguments.contains("often") ? 8 : 1) {
            made += 1; w.backgroundColor = NSColor(hue: CGFloat(made % 12) / 12, saturation: 0.3, brightness: 0.95, alpha: 1); w.makeKeyAndOrderFront(nil); me.activate(ignoringOtherApps: true); _ = until(3) { NSWorkspace.shared.frontmostApplication?.processIdentifier == getpid() }; spin(0.3)
            let before = Set((try? fm.contentsOfDirectory(atPath: folder.path)) ?? []); key(kVK_ANSI_X, .maskAlternate); spin(1.2)
            drag(CGPoint(x: 260, y: top - 400), CGPoint(x: 560, y: top - 260)); let s = until(4) { caught() == before.count + 1 }; ok("⌥X and a drag take the screenshot", s != nil, ms(s))
            if s == nil { sh("/usr/bin/pkill", ["-P", "\(pid)", "screencapture"]) }
            also = ((try? fm.contentsOfDirectory(atPath: folder.path)) ?? []).filter { !before.contains($0) }; let t = until(6) { removers().count >= 1 }
            ok("and it goes straight into the chat, with T3 in front", inFront() && removers().count == 1, ms(t)); spin(1.8); if !inFront() { t3.activate(); _ = until(2, inFront) }; tidyChat(); ok("and is removed again", removers().isEmpty)
        }
        // 12. ⌥⇧X: copied, T3 in front with its search. No chat is chosen here: the search is closed again and ⌘V goes into the chat of this test
        func role() -> String { get(root, kAXFocusedUIElementAttribute).flatMap { get($0 as! AXUIElement, kAXRoleAttribute) as? String } ?? "none" }
        made += 1; w.backgroundColor = NSColor(hue: CGFloat(made % 12) / 12, saturation: 0.3, brightness: 0.95, alpha: 1); w.makeKeyAndOrderFront(nil); me.activate(ignoringOtherApps: true); _ = until(3) { NSWorkspace.shared.frontmostApplication?.processIdentifier == getpid() }; spin(0.3)
        let before2 = Set((try? fm.contentsOfDirectory(atPath: folder.path)) ?? []); key(kVK_ANSI_X, [.maskAlternate, .maskShift]); spin(1.2)
        drag(CGPoint(x: 270, y: top - 390), CGPoint(x: 540, y: top - 270)); let s2 = until(4) { caught() == before2.count + 1 }; ok("⌥⇧X and a drag take the screenshot", s2 != nil, ms(s2)); if s2 == nil { sh("/usr/bin/pkill", ["-P", "\(pid)", "screencapture"]) }
        also = ((try? fm.contentsOfDirectory(atPath: folder.path)) ?? []).filter { !before2.contains($0) }; let o = until(6) { inFront() && ChatBox.isSearch(role()) }
        ok("T3 comes with its search open, nothing in the chat", o != nil && removers().isEmpty, "\(ms(o)), cursor in \(role())"); ok("and the screenshot is on the clipboard", NSPasteboard.general.types?.contains(.fileURL) == true)
        if o != nil, inFront() { key(kVK_ANSI_K, .maskCommand); ok("the search closes", until(2) { !ChatBox.isSearch(role()) } != nil, "cursor in \(role())"); spin(0.3) }
        if inFront(), role() == kAXTextAreaRole { key(kVK_ANSI_V, .maskCommand); let t = until(5) { removers().count >= 1 }; ok("⌘V then puts it in the chat", removers().count == 1, ms(t)); spin(0.5); tidyChat(); ok("and that is removed again", removers().isEmpty) }
    }
    w.orderOut(nil); windowed = false; me.setActivationPolicy(.accessory)
}
Paster.restore(clip)
finish()
