import AppKit
import WebKit
import ObjectiveC

// The same as chrome.mjs, in Safari's engine: gemini.google.com signed out, in a web view that is never shown, with a clipboard of its own.
// web.sh safari starts it: safari <work folder> <look.js>. Nothing is sent: no Return, no click.
setbuf(stdout, nil)
let work = CommandLine.arguments[1], look = try! String(contentsOfFile: CommandLine.arguments[2], encoding: .utf8)
let priv = NSPasteboard(name: .init("handful.test.safari.\(getpid())"))
extension NSPasteboard {
    @objc class func handfulGeneral() -> NSPasteboard { priv }
    @objc class func handfulNamed(_ n: NSString) -> NSPasteboard { priv }
}
method_exchangeImplementations(class_getClassMethod(NSPasteboard.self, NSSelectorFromString("generalPasteboard"))!, class_getClassMethod(NSPasteboard.self, #selector(NSPasteboard.handfulGeneral))!)
method_exchangeImplementations(class_getClassMethod(NSPasteboard.self, NSSelectorFromString("pasteboardWithName:"))!, class_getClassMethod(NSPasteboard.self, #selector(NSPasteboard.handfulNamed(_:)))!)
@discardableResult func put(_ a: [String]) -> String {
    let p = Process(), out = Pipe(); p.executableURL = URL(fileURLWithPath: work + "/put"); p.arguments = a; p.standardOutput = out; try! p.run()
    let d = out.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit(); return String(decoding: d, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
}

let app = NSApplication.shared; app.setActivationPolicy(.prohibited)
let conf = WKWebViewConfiguration(); conf.websiteDataStore = .nonPersistent()      // signed out, nothing kept
conf.applicationNameForUserAgent = "Version/27.0 Safari/605.1.15"      // the page Safari gets; without it the site serves another one
let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 1440, height: 813), configuration: conf)
let win = NSWindow(contentRect: web.frame, styleMask: [.borderless], backing: .buffered, defer: false); win.contentView = web      // never shown

@MainActor func sleep(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e9)) }
@MainActor func js(_ s: String) async -> Any? { await withCheckedContinuation { c in web.evaluateJavaScript("(() => { \(s) })()") { v, e in if let e { print("      page error:", (e as NSError).userInfo["WKJavaScriptExceptionMessage"] ?? e) }; c.resume(returning: v) } } }
struct State: Decodable { let address, cursor, box: String; let window: [Int]; let boxAt, cardAt: [Int]?; let buttons, fileInputs, messages, asks: [String]; let pictures: Int }
struct Got: Decodable { struct File: Decodable { let name, type: String; let bytes: Int }; let kind: String; let types: [String]; let files: [File] }
@MainActor func state() async -> State { try! JSONDecoder().decode(State.self, from: ((await js("return JSON.stringify(__hf.state())")) as! String).data(using: .utf8)!) }
@MainActor func got() async -> Got? { (await js("return __hf.got[0] ? JSON.stringify(__hf.got[0]) : null") as? String).flatMap { try? JSONDecoder().decode(Got.self, from: Data($0.utf8)) } }
@MainActor func paste() { win.makeFirstResponder(web); NSApp.sendAction(Selector(("paste:")), to: web, from: nil) }      // what ⌘V does in Safari
@MainActor func loaded() async { await sleep(0.3); for _ in 0..<150 { if !web.isLoading { return }; await sleep(0.1) } }
@MainActor func go() async { web.load(URLRequest(url: URL(string: "https://gemini.google.com/app")!)); await loaded(); await sleep(4); _ = await js(look) }
@MainActor func picture(_ n: String) async { if let i = try? await web.takeSnapshot(configuration: nil), let t = i.tiffRepresentation, let png = NSBitmapImageRep(data: t)?.representation(using: .png, properties: [:]) { try? FileManager.default.createDirectory(atPath: work + "/shots", withIntermediateDirectories: true); try? png.write(to: URL(fileURLWithPath: "\(work)/shots/safari-\(n).png")) } }
func done(_ c: Int32) -> Never { priv.releaseGlobally(); exit(c) }

Task { @MainActor in
    web.loadHTMLString("<div id=b contenteditable></div>", baseURL: nil); await loaded()
    let mark = "handful-mark-\(getpid())"; put(["text", priv.name.rawValue, mark]); _ = await js("b.focus()"); paste(); await sleep(0.5)
    guard (await js("return b.textContent === '\(mark)'") as? Bool) == true else { print("FAIL Safari's engine does not read the clipboard of the test: nothing else tried"); done(1) }
    print("PASS Safari's engine reads a clipboard of its own, yours is not used")

    let pics = work + "/pics", f = { (i: Int) in "\(pics)/handful-check-\(i).png" }, order = [3, 1, 2, 7, 5, 4, 6, 11, 9, 8, 10]
    let sets: [(String, [String])] = [("one", [f(1)]), ("three", order.prefix(3).map(f)), ("ten", order.filter { $0 != 11 }.map(f)), ("eleven", order.map(f)),
        ("png jpg heic", [f(1), pics + "/kind.jpg", pics + "/kind.heic"]), ("tall and wide", [pics + "/tall.png", pics + "/wide.png"]), ("over 100 MB", [pics + "/over100mb.png"])]
    await go(); var s = await state()
    print("address", s.address, "window", s.window.map(String.init).joined(separator: "x"))
    print("cursor on a new chat:", s.cursor); print("message box:", s.box, "at", s.boxAt ?? [], "card", s.cardAt ?? [])
    print("buttons at the box:", s.buttons.joined(separator: " | ")); print("file inputs:", s.fileInputs.isEmpty ? "none" : s.fileInputs.joined(separator: " | "))
    if !s.messages.isEmpty { print("messages on the page:", s.messages.joined(separator: " / ")) }
    await picture("new")
    guard s.address.hasPrefix("gemini.google.com"), s.boxAt != nil else { print("not a page with a message box: nothing pasted"); done(0) }
    for (label, files) in [("nothing pasted", [String]())] + sets {      // the first round: what does the page say by itself?
        await go(); let before = await state()
        let wrote = files.isEmpty ? "" : put(["copy", priv.name.rawValue] + files)
        _ = await js("__hf.focusBox()"); let t = Date(); if !files.isEmpty { paste() }
        var after = before, said = Set<String>()
        for _ in 0..<16 { await sleep(0.5); after = await state(); said.formUnion(after.messages); if !files.isEmpty && after.pictures >= before.pictures + files.count { break } }
        let g = await got(), fresh = said.subtracting(before.messages).sorted(), names = g?.files.map(\.name).joined(separator: " ") ?? ""
        print("\(label): the page was handed \(g.map { String($0.files.count) } ?? "no paste") of \(files.count)\(g?.files.count == files.count ? (names == wrote ? ", same order" : ", OTHER ORDER OR NAMES: \(names)") : ""); pictures shown \(after.pictures - before.pictures) [\(Int(Date().timeIntervalSince(t) * 1000)) ms]\(fresh.isEmpty ? "; no message" : "; it says: " + fresh.joined(separator: " / "))")
        if files.count < 4, let g, !g.files.isEmpty { print("     handed:", g.files.map { "\($0.name) \($0.type.isEmpty ? "no type" : $0.type) \($0.bytes / 1024) KB" }.joined(separator: ", ")) }
        let asks = after.asks.filter { !before.asks.contains($0) }
        if !asks.isEmpty { print("     and then it asks:", asks.joined(separator: " / ")) }
        await picture("paste-" + label.replacingOccurrences(of: " ", with: "-"))
    }
    done(0)
}
DispatchQueue.main.asyncAfter(deadline: .now() + 240) { print("FAIL took too long, stopped"); done(1) }
app.run()
