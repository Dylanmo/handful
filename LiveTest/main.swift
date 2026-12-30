import AppKit
import ApplicationServices
import Carbon.HIToolbox
import CoreAudio

// Tests the installed Handful, with its own macOS permission, on the real T3. This tool is only the hands and eyes: it presses keys, moves the mouse and looks at what happened.
// Handful runs with sample pictures and its own settings (--demo). Return is never pressed, so nothing can be sent. The samples are taken out of the chat again.
// Run only when nobody uses the Mac or speaks to it, and T3 is in front. It borrows mouse, keys and clipboard for about 25 seconds.
setbuf(stdout, nil)
var bad = 0
func ok(_ n: String, _ c: Bool, _ more: String = "") { print((c ? "PASS " : "FAIL ") + n + (more.isEmpty ? "" : "  [\(more)]")); if !c { bad += 1 } }
func spin(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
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
if CommandLine.arguments.contains("--mic") { print(micBusy() ? "in use" : "free"); exit(micBusy() ? 1 : 0) }
if micBusy() { print("a microphone is in use, nothing tested"); exit(3) }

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
func calm() { if micBusy() { print("a microphone came on, stopped here"); bad += 1; tidyChat(); finish() } }
func key(_ c: Int, _ f: CGEventFlags = []) { calm(); for d in [true, false] { let e = CGEvent(keyboardEventSource: CGEventSource(stateID: .combinedSessionState), virtualKey: CGKeyCode(c), keyDown: d); e?.flags = f; e?.post(tap: .cghidEventTap) } }
let top = NSScreen.screens[0].frame.maxY, mouse = NSEvent.mouseLocation
func click(_ p: CGPoint, _ n: Int) { calm(); CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap); spin(0.12)
    for k in 1...n { for t in [CGEventType.leftMouseDown, .leftMouseUp] { let e = CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: p, mouseButton: .left); e?.setIntegerValueField(.mouseEventClickState, value: Int64(k)); e?.post(tap: .cghidEventTap) }; spin(0.06) } }

// Handful's own windows, seen from outside. Counted from the top of the screen.
sh("/usr/bin/open", ["-n", "-g", bundle, "--args", "--demo", tmp.path])
var pid: pid_t = 0; _ = until(5) { pid = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle(path: bundle)?.bundleIdentifier ?? "").first?.processIdentifier ?? 0; return pid != 0 }; spin(1)
func windows() -> [CGRect] { ((CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]]) ?? []).filter { $0[kCGWindowOwnerPID as String] as? pid_t == pid && ($0[kCGWindowBounds as String] as? NSDictionary) != nil }.compactMap { CGRect(dictionaryRepresentation: $0[kCGWindowBounds as String] as! NSDictionary) }.filter { $0.height > 60 } }
func strip() -> CGRect? { windows().first { $0.height == Strip.height && $0.width >= 280 } }
func peek() -> Bool { windows().contains { $0.height > 160 } }
func shoot(_ name: String) { guard let f = strip() else { return }; sh("/usr/sbin/screencapture", ["-x", "-R", "\(Int(f.minX - 40)),\(Int(f.minY - 40)),\(Int(f.width + 80)),\(Int(f.height + 130))", "\(out)/\(name).png"]) }
/// Middle of sample i in the strip: the first two are a group, then the other two.
func spot(_ i: Int) -> CGPoint? { guard let f = strip() else { return nil }; var x = f.minX + 14
    for k in 0..<i { x += Card.shape(NSSize(width: sizes[k].0, height: sizes[k].1)).width + (k == firstGroup - 1 ? 18 : 9) }
    return CGPoint(x: x + Card.shape(NSSize(width: sizes[i].0, height: sizes[i].1)).width / 2, y: f.minY + 42 + 5 + 36) }
let firstGroup = Store.groups(sizes.indices.map { Shot(url: tmp, date: now.addingTimeInterval(-Double($0) * 400 - 60), bytes: 1, fromClipboard: false) }, now: now)[0].shots.count
func inFront() -> Bool { NSWorkspace.shared.frontmostApplication?.processIdentifier == t3.processIdentifier }

let clip = Paster.snapshot(), kinds = (NSPasteboard.general.types ?? []).map(\.rawValue)
func finish() -> Never {
    if pid != 0 { kill(pid, SIGTERM) }; CGWarpMouseCursorPosition(CGPoint(x: mouse.x, y: top - mouse.y)); try? fm.removeItem(at: tmp)
    print(bad == 0 ? "ALL PASS" : "\(bad) FAILED"); exit(bad == 0 ? 0 : 1)
}
ok("Handful runs", pid != 0); ok("no sample in the chat before we start", removers().isEmpty); if bad > 0 { finish() }

func arrived() -> [String] { ((try? String(contentsOf: tmp.appendingPathComponent("keys.txt"), encoding: .utf8)) ?? "").split(separator: " ").map(String.init) }
/// Two pairs of eyes on Esc: one before every key filter on this Mac, one after all of them. Other keys are not looked at.
var early = 0, late = 0
func eye(_ place: CGEventTapPlacement, _ tap: CGEventTapLocation, _ c: @escaping CGEventTapCallBack) { if let t = CGEvent.tapCreate(tap: tap, place: place, options: .listenOnly, eventsOfInterest: 1 << CGEventType.keyDown.rawValue, callback: c, userInfo: nil) { CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, t, 0), .commonModes); CGEvent.tapEnable(tap: t, enable: true) } else { print("      no tap") } }
eye(.headInsertEventTap, .cghidEventTap) { _, _, e, _ in if e.getIntegerValueField(.keyboardEventKeycode) == 53 { early += 1 }; return Unmanaged.passUnretained(e) }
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
let folder = tmp.appendingPathComponent("base/Clipboard"); func caught() -> Int { (try? fm.contentsOfDirectory(atPath: folder.path).count) ?? 0 }; let had = caught()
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
Paster.restore(clip)
finish()
