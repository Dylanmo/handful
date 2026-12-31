import AppKit
import ImageIO
import UniformTypeIdentifiers

// Situations from daily use, without a permission, without the real clipboard and without anybody's screen: ./usecases.sh [seconds for the long run]
// The self-test asks "does each part do its job". This asks "what if someone really uses it": 600 screenshots, strange names, a file that is thrown away while the strip is open.
setbuf(stdout, nil); _ = NSApplication.shared
var bad = 0
func ok(_ n: String, _ c: Bool, _ more: String = "") { print((c ? "PASS " : "FAIL ") + n + (more.isEmpty ? "" : "  [\(more)]")); if !c { bad += 1 } }
/// A question that only the real app can answer. It counts as a failure when it is decided.
func note(_ n: String, _ c: Bool, _ more: String = "") { print((c ? "PASS " : "OPEN ") + n + (more.isEmpty ? "" : "  [\(more)]")) }
func spin(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
@discardableResult func until(_ s: Double, _ c: () -> Bool) -> Bool { let t = Date(); while Date().timeIntervalSince(t) < s { if c() { return true }; spin(0.02) }; return c() }
func ms(_ f: () -> Void) -> Int { let t = Date(); f(); return Int(Date().timeIntervalSince(t) * 1000) }
let fm = FileManager.default, tmp = fm.temporaryDirectory.appendingPathComponent("handful-uses-\(getpid())"), now = Date()
let suite = "handful.uses.\(getpid())"

/// One Handful with folders, settings and a clipboard of its own, in front of a pretended chat app.
final class Rig {
    let store: Store, app: App, box: SelfTest.GoodBox, board: NSPasteboard, saved: URL, cache: URL, prefs: UserDefaults; var said: [String] = []
    init(_ n: String, in chat: ChatApp?, may: Bool = false) {
        let d = tmp.appendingPathComponent(n); saved = d.appendingPathComponent("saved"); cache = d.appendingPathComponent("cache"); try! fm.createDirectory(at: saved, withIntermediateDirectories: true)
        prefs = UserDefaults(suiteName: "\(suite).\(n)")!; board = NSPasteboard(name: .init("\(suite).\(n)")); board.clearContents(); box = SelfTest.GoodBox(board)
        store = Store(savedFolder: saved, base: d.appendingPathComponent("base"), defaults: prefs)
        app = App(store: store, prefs: prefs, board: board, chat: box, cache: cache, sent: d.appendingPathComponent("sent"))
        app.known = { _ in chat }; app.may = { _ in may }; app.here = { $0 == chat ? $0.bundles[0] : nil }; app.running = { _ in nil }; app.shows = false; app.inFront = { NSRunningApplication.current }; app.onSay = { [unowned self] in said.append($0) }
    }
    @discardableResult func shot(_ name: String, _ data: Data, age: Double = 5) -> URL { SelfTest.file(saved, name, data, age: age, from: now) }
    var files: [URL] { board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? [] }
    /// Opens the strip, picks these by name, and waits until they are copied.
    func copy(_ names: [String], before: (Strip) -> Void = { _ in }) { app.open(); let s = app.strip!; for n in names { if let x = s.all.first(where: { $0.url.lastPathComponent == n }) { s.toggle(x) } else { print("      not in the strip: \(n)") } }; before(s); said = []; app.paste(s.picked); until(20) { !said.isEmpty } }
    func end() { app.close(); board.releaseGlobally(); prefs.removePersistentDomain(forName: board.name.rawValue) }
}
func size(_ u: URL) -> Int { (try? fm.attributesOfItem(atPath: u.path)[.size] as? Int) ?? 0 }
func readable(_ u: URL) -> Bool { CGImageSourceCreateWithURL(u as CFURL, nil).map { CGImageSourceGetCount($0) > 0 && CGImageSourceCreateImageAtIndex($0, 0, nil) != nil } ?? false }
func encoded(_ png: Data, _ t: UTType) -> Data? { let r = NSBitmapImageRep(data: png)!.cgImage!, d = NSMutableData(); guard let o = CGImageDestinationCreateWithData(d, t.identifier as CFString, 1, nil) else { return nil }; CGImageDestinationAddImage(o, r, nil); return CGImageDestinationFinalize(o) ? d as Data : nil }
let claude = ChatApp.all[1], chatgpt = ChatApp.all[2], gemini = ChatApp.all[3], chats = [ChatApp.t3, claude, chatgpt, gemini]
/// The parts do not need each other, so usecases.sh runs them side by side.
let part = CommandLine.arguments.dropFirst().compactMap { $0.hasPrefix("part") ? Int($0.dropFirst(4)) : nil }.first
func on(_ n: Int) -> Bool { part == nil || part == n }
let long = CommandLine.arguments.dropFirst().compactMap(Double.init).first ?? 15

// 1. Three pictures for each chat app, copied in the order they were picked, original files
if on(1) { for c in chats { let r = Rig("three-\(c.name)", in: c); for i in 1...4 { r.shot("s\(i).png", SelfTest.picture(300 + i, 200, text: "\(i)"), age: Double(i) * 10) }
    r.copy(["s3.png", "s1.png", "s2.png"]); ok("\(c.name): three in the order I picked them", r.files.map(\.lastPathComponent) == ["s3.png", "s1.png", "s2.png"] && r.said.first?.hasPrefix("3 copied") == true, r.said.first ?? "nothing said"); r.end() } }

// 2. Names as people have them
if on(1) { let r = Rig("names", in: claude), names = ["Screenshot 2026-12-30 at 11.14.05 PM.png", "ภาพหน้าจอ 2569-12-30.png", "schermafbeelding “één”.png", "a.b.c (1 box).png", "🧾 bon #3 100%.png", String(repeating: "x", count: 240) + ".png"]
    for (i, n) in names.enumerated() { r.shot(n, SelfTest.picture(200 + i, 120), age: Double(i)) }
    r.copy(names); ok("strange names: all six arrive", r.files.map { $0.lastPathComponent.precomposedStringWithCanonicalMapping } == names.map(\.precomposedStringWithCanonicalMapping) && r.files.allSatisfy(readable), "\(r.files.count)")
    r.app.open(); let s = r.app.strip!, x = s.all.first { $0.url.lastPathComponent.hasPrefix("xxx") }!; s.mark(x, CGRect(x: 0.1, y: 0.1, width: 0.5, height: 0.5)); r.said = []; r.app.paste(s.picked); until(5) { !r.said.isEmpty }
    let got = r.files; ok("a very long name keeps its box", got.count == 1 && got[0] != x.url && readable(got[0]), got.first.map { "\($0.lastPathComponent.count) long" } ?? "nothing"); r.end() }

// 3. Kinds of pictures. The chat apps all take png and jpg; macOS can also save heic
if on(1) { for c in chats { let r = Rig("kinds-\(c.name)", in: c), p = SelfTest.picture(640, 400, text: "k"); var n: [String] = []
        for (t, e) in [(UTType.png, "png"), (.jpeg, "jpg"), (.heic, "heic"), (.webP, "webp")] { if let d = encoded(p, t) { r.shot("k.\(e)", d); n.append("k.\(e)") } else { print("      this Mac cannot write \(e)") } }
        r.copy(n); let e = r.files.map { $0.pathExtension.lowercased() }; ok("\(c.name): a heic screenshot goes in as something it can read", r.files.count == n.count && !e.contains("heic") && r.files.allSatisfy(readable), e.joined(separator: " ")); r.end() } }

// 4. A web page of 30,000 pixels high. Claude says no above 8000, so it goes in parts
if on(1) { let r = Rig("tall", in: claude); r.shot("tall.png", SelfTest.picture(900, 30000, text: "t")); r.shot("wide.png", SelfTest.picture(12000, 700, text: "w"), age: 9); r.copy(["tall.png", "wide.png"])
    let px = r.files.compactMap(Thumbs.pixels); ok("Claude: nothing above 8000 pixels", px.count == 18 && px.allSatisfy { max($0.width, $0.height) <= 8000 }, px.map { "\(Int($0.width))x\(Int($0.height))" }.joined(separator: " ")); r.end() }

// 4b. Claude: a long page goes in parts that can still be read, in order, with nothing missing
if on(1) { func px(_ u: [URL]) -> [NSSize] { u.compactMap(Thumbs.pixels) }
    for (w, h, n) in [(900, 30000, 13), (12000, 700, 5), (1179, 7000, 3), (2880, 15000, 7)] { let c = Parts.cuts(w, h), long = max(w, h)
        ok("parts of \(w)x\(h): \(n), no gap, none above 2576 pixels", c.map { c in c.starts.count == n && c.length <= 2576 && c.starts[0] == 0 && c.starts.last! + c.length == long && zip(c.starts, c.starts.dropFirst()).allSatisfy { $1 - $0 <= c.length - Parts.overlap } } == true, c.map { "\($0.starts.count) of \($0.length)" } ?? "not cut") }
    ok("ordinary screenshots are not cut", [(3840, 2160), (5120, 2880), (1179, 2556), (5120, 1440), (900, 4000), (9000, 6000), (900, 5200)].allSatisfy { Parts.cuts($0.0, $0.1) == nil })
    let tiny = Parts.cuts(900, 200_000)!; ok("an endless page: never a part above 8000", tiny.length <= 8000 && tiny.starts.last! + tiny.length == 200_000, "\(tiny.starts.count) of \(tiny.length)")
    let r = Rig("parts", in: claude); r.shot("a.png", SelfTest.picture(700, 400, text: "a"), age: 30); r.shot("page.png", SelfTest.picture(900, 9000, text: "p"), age: 20); r.shot("b.png", SelfTest.picture(700, 401, text: "b"), age: 10)
    r.copy(["a.png", "page.png", "b.png"]); ok("Claude: the parts stand where the page was picked", r.files.map(\.lastPathComponent) == ["a.png", "page (part 1 of 4).png", "page (part 2 of 4).png", "page (part 3 of 4).png", "page (part 4 of 4).png", "b.png"] && r.files.allSatisfy(readable), r.files.map(\.lastPathComponent).joined(separator: " | ")); ok("and it says why there are more", r.said.first?.contains("A long picture is in parts.") == true, r.said.first ?? ""); r.end()
    for c in [chatgpt, gemini, ChatApp.t3] { let r = Rig("whole-\(c.name)", in: c); r.shot("page.png", SelfTest.picture(900, 9000, text: "p")); r.copy(["page.png"]); ok("\(c.name): the page goes whole, as before", r.files.map(\.lastPathComponent) == ["page.png"]); r.end() }
    let many = Rig("parts-full", in: claude); for i in 1...18 { many.shot("f\(i).png", SelfTest.picture(100 + i, 90), age: Double(i)) }; many.shot("page.png", SelfTest.picture(900, 30000, text: "p"), age: 30)
    many.copy((1...18).map { "f\($0).png" } + ["page.png"]); ok("18 pictures and a page: not cut, so nothing falls off Claude's 20", many.files.count == 19, "\(many.files.count)"); many.end()
    let boxed = Rig("parts-box", in: claude); boxed.shot("page.png", SelfTest.picture(900, 9000, text: "p")); boxed.app.open(); let s = boxed.app.strip!; s.mark(s.all[0], CGRect(x: 0.1, y: 0.9, width: 0.8, height: 0.05)); boxed.said = []; boxed.app.paste(s.picked); until(10) { !boxed.said.isEmpty }
    ok("a page with a box: cut after the box is drawn", boxed.files.count == 4 && px(boxed.files).allSatisfy { $0.width == 900 }, boxed.files.map(\.lastPathComponent).last ?? "nothing")
    let dragged = boxed.app.files(for: [boxed.store.recent()[0]]); ok("dragging gives one file for one card", dragged.count == 1, "\(dragged.count)"); boxed.end() }

// 5. Thrown away, or not finished, while the strip is open
if on(2) { let r = Rig("gone", in: claude); for i in 1...3 { r.shot("g\(i).png", SelfTest.picture(210 + i, 120), age: Double(i)) }
    r.copy(["g1.png", "g2.png", "g3.png"]) { _ in try! fm.removeItem(at: r.saved.appendingPathComponent("g2.png")) }
    ok("one thrown away meanwhile: the other two still go, and it counts two", r.files.map(\.lastPathComponent) == ["g1.png", "g3.png"] && r.said.first?.hasPrefix("2 of 3 copied") == true, "\(r.files.map(\.lastPathComponent)) \(r.said.first ?? "")")
    let keep = "mine"; r.board.clearContents(); r.board.setString(keep, forType: .string); r.copy(["g1.png"]) { _ in try! fm.removeItem(at: r.saved.appendingPathComponent("g1.png")) }
    ok("the only one thrown away: your clipboard stays, and it says so", r.board.string(forType: .string) == keep && r.said.first?.contains("copied") == false, r.said.first ?? "nothing said"); r.end() }
if on(2) { let r = Rig("broken", in: claude); r.shot("good.png", SelfTest.picture(222, 120)); r.shot("empty.png", Data(), age: 1); r.shot("half.png", SelfTest.picture(900, 900, noise: true).prefix(4000) as Data, age: 2)
    r.app.open(); ok("an empty file is not offered", r.app.strip!.all.map(\.url.lastPathComponent).contains("empty.png") == false, r.app.strip!.all.map(\.url.lastPathComponent).joined(separator: " ")); r.end() }

// 6. The picture was changed in Markup and saved under the same name: the strip shows the new one
if on(2) { let r = Rig("markup", in: claude); let u = r.shot("m.png", SelfTest.picture(400, 300, hue: 0.0)); r.app.open(); spin(0.3); let a = Thumbs.load(u, side: Card.side), pa = Thumbs.pixels(u); r.app.close()
    r.shot("m.png", SelfTest.picture(400, 200, hue: 0.6)); r.app.open(); spin(0.3); let b = Thumbs.load(u, side: Card.side), pb = Thumbs.pixels(u)
    ok("changed in Markup: the new picture shows", a !== b && pa != pb && pb == NSSize(width: 400, height: 200), "\(pb.map { "\($0)" } ?? "none")"); r.end() }

// 7. A lot of them
if on(2) { let r = Rig("many", in: claude), one = SelfTest.picture(1200, 800, text: "m"); for i in 0..<600 { r.shot("m\(i).png", one, age: Double(i) * 100) }
    let a = ms { r.app.open() }; ok("600 screenshots: the strip opens within a quarter of a second", a < 250, "\(a) ms"); ok("and shows the newest 40", r.app.strip!.all.count == 40)
    r.app.close(); let b = ms { r.app.open() }; ok("the second time too", b < 250, "\(b) ms"); r.end() }

// 8. More than an app takes in one go
if on(1) { for (c, most) in [(claude, 20), (gemini, 10)] { let r = Rig("over-\(c.name)", in: c); for i in 1...(most + 2) { r.shot("o\(i).png", SelfTest.picture(100 + i, 90), age: Double(i)) }
        r.copy((1...(most + 2)).map { "o\($0).png" }); ok("\(c.name): \(most + 2) copied, and it warns", r.files.count == most + 2 && r.said.first?.contains("only \(most)") == true, r.said.first ?? ""); r.end() } }

// ChatGPT: ⌥⇧X opens a new chat by the app's own link
if on(1) { let r = Rig("gpt-new", in: chatgpt); var went: [String] = []; r.app.link = { went.append($0.absoluteString); return true }; r.app.mayShoot = { true }
    r.app.capture = { to, done in try! SelfTest.picture(300, 200, text: "n").write(to: to); done() }; r.app.shoot(choose: true); until(5) { !r.said.isEmpty }
    ok("ChatGPT: ⌥⇧X copies, opens a new chat in Chat by the app's link, and says to press ⌘V", went == ["codex://threads/new?mode=chat"] && r.said == ["Copied. Press ⌘V in the new ChatGPT chat."] && r.files.count == 1, "\(went) \(r.said)"); r.end() }

// ChatGPT: 20 pictures in one message (13 Feb 2026), 20 MB a picture, and two apps that are one to Handful
if on(3) {
    let r = Rig("gpt-over", in: chatgpt); for i in 1...22 { r.shot("o\(i).png", SelfTest.picture(100 + i, 90), age: Double(i)) }
    r.copy((1...20).map { "o\($0).png" }); ok("ChatGPT: 20 copied, no warning", r.files.count == 20 && r.said.first?.contains("only") == false, r.said.first ?? "")
    r.copy((1...21).map { "o\($0).png" }); ok("ChatGPT: 21 copied, all of them, and it warns", r.files.count == 21 && r.said.first?.contains("only 20") == true, r.said.first ?? ""); r.end()
    let e = Rig("gpt-edge", in: chatgpt); var edge = SelfTest.picture(640, 400, text: "e"); edge.append(Data(count: chatgpt.image - edge.count))
    e.shot("edge.png", edge); var over = edge; over.append(0); e.shot("over.png", over, age: 9); e.copy(["edge.png", "over.png"])
    ok("ChatGPT: exactly 20 MB goes as it is, one byte more gets a smaller copy", e.files.count == 2 && e.files.first?.lastPathComponent == "edge.png" && e.files.first.map(size) == chatgpt.image && e.files.last?.lastPathComponent != "over.png" && e.files.last.map(size) ?? .max <= chatgpt.image && e.files.allSatisfy(readable), e.files.map { "\($0.lastPathComponent) \(size($0))" }.joined(separator: ", ")); e.end()
    ok("ChatGPT is also asked the way VoiceOver asks, the others are not", ChatBox.asks("com.openai.codex").contains("AXEnhancedUserInterface") && [App.t3, claude.bundles[0], gemini.bundles[0]].allSatisfy { ChatBox.asks($0) == ["AXManualAccessibility"] })
    ok("the old ChatGPT app is ChatGPT too, and the new one wins when both are there", ChatApp.of("com.openai.chat") == chatgpt && chatgpt.here { _ in true } == "com.openai.codex" && chatgpt.here { $0 == "com.openai.chat" } == "com.openai.chat")
}

// Gemini takes 100 MB a picture
if on(2) { let r = Rig("huge", in: gemini), d = SelfTest.picture(6500, 5500, noise: true); r.shot("huge.png", d); r.copy(["huge.png"]); let z = r.files.first.map(size) ?? 0
    ok("Gemini: \(d.count / 1_048_576) MB becomes less than 100 MB", d.count > gemini.image && z > 0 && z <= gemini.image, "\(z / 1_048_576) MB"); r.end() }

// 9. Big ones: 24 MP photo-like screenshots
if on(2) { let r = Rig("big", in: chatgpt), d = SelfTest.picture(3000, 2700, noise: true); r.shot("big.png", d); let t = Date(); r.copy(["big.png"]); let z = r.files.first.map(size) ?? 0
    ok("ChatGPT: \(d.count / 1_048_576) MB becomes less than 20 MB", z > 0 && z <= chatgpt.image, "\(z / 1_048_576) MB in \(Int(Date().timeIntervalSince(t) * 1000)) ms"); r.end() }

// A chat website in a browser. Handful knows the browser, not the site
if on(1) { let r = Rig("web", in: nil), names = [3, 1, 2, 7, 5, 4, 6, 11, 9, 8, 10].map { "w\($0).png" }; r.app.browser = { _ in Browser.files }
    for i in 1...11 { r.shot("w\(i).png", SelfTest.picture(100 + i, 90), age: Double(i)) }
    r.copy(names); ok("browser: eleven copied in the order I picked them, and no remark about a limit", r.files.map(\.lastPathComponent) == names && r.said == ["11 copied. Press ⌘V to paste them."], r.said.first ?? "nothing said")
    r.shot("h.heic", encoded(SelfTest.picture(640, 400, text: "h"), .heic)!, age: 0.5)
    r.copy(["h.heic"]); ok("browser: a heic screenshot goes as a picture every website reads", r.files.count == 1 && ["png", "jpg"].contains(r.files[0].pathExtension) && readable(r.files[0]), r.files.first?.lastPathComponent ?? "nothing")
    r.app.open(); let dragged = r.app.files(for: [r.app.strip!.all.first { $0.url.lastPathComponent == "h.heic" }!]); r.app.close(); ok("browser: dragged from the strip too", dragged.first.map { $0.pathExtension != "heic" } == true, dragged.first?.lastPathComponent ?? "nothing")
    r.app.browser = { _ in nil }; r.copy(["h.heic"]); ok("another app, like Finder: the file stays as it is", r.files.map(\.lastPathComponent) == ["h.heic"], r.files.first?.lastPathComponent ?? "nothing")
    ok("macOS knows Safari as a browser, and Finder not", Browser.isOne("com.apple.Safari") && !Browser.isOne("com.apple.finder") && !Browser.isOne(nil)); r.end() }
if on(1) { for n in [10, 11] { let r = Rig("app-\(n)", in: gemini); for i in 1...n { r.shot("a\(i).png", SelfTest.picture(100 + i, 90), age: Double(i)) }
        r.copy((1...n).map { "a\($0).png" }); ok("Gemini app: \(n) pictures, \(n > 10 ? "it warns" : "no remark")", r.files.count == n && (r.said.first?.contains("only 10") == true) == (n > 10), r.said.first ?? "nothing said"); r.end() } }
if on(3) { let r = Rig("web-switch", in: nil, may: true); r.app.browser = { _ in Browser.files }; r.shot("p1.png", SelfTest.picture(301, 90)); r.box.cursor = false
    r.app.open(); r.app.strip!.toggle(r.app.strip!.all[0]); r.app.paste(r.app.strip!.picked); until(5) { !r.box.got.isEmpty || !r.said.isEmpty }
    ok("browser, with the one big switch of macOS 27.2 and older: nothing is pasted while the cursor is in no text box", r.box.got.isEmpty, r.box.got.isEmpty ? "" : "Handful pastes anyway, then takes the clipboard back"); spin(2); r.end() }

// 10. Fast hands
if on(3) { let r = Rig("fast", in: claude); r.app.watcher.onPicture = { r.store.saveClipboard(png: $0) }; r.app.watcher.start()
    for i in 1...6 { r.board.clearContents(); r.board.setData(SelfTest.picture(300 + i, 90), forType: .png); spin(0.7) }
    ok("six clipboard screenshots in four seconds: all kept", r.store.recent().count == 6, "\(r.store.recent().count)")
    r.board.clearContents(); r.board.setData(SelfTest.picture(400, 90), forType: .png); r.app.open(); ok("⌥S in the same moment shows the newest first", r.app.strip?.all.first.flatMap { Thumbs.pixels($0.url)?.width } == 400); r.app.close()
    r.said = []; for _ in 1...3 { r.app.open(); let s = r.app.strip!; s.toggle(s.all[0]); r.app.paste(s.picked) }; until(5) { r.said.count >= 3 }; spin(0.3); ok("copying three times in a row leaves one picture on the clipboard, and no copy of itself in the strip", r.files.count == 1 && r.store.recent().count == 7, "\(r.files.count), \(r.store.recent().count)")
    r.board.clearContents(); r.board.setString("a password", forType: .string); spin(0.8); ok("text you copy after that is left alone", r.board.string(forType: .string) == "a password" && r.store.recent().count == 7); r.end() }

// 11. It pastes for you: your own clipboard comes back
if on(3) { for c in chats.dropFirst() { let r = Rig("lend-\(c.name)", in: c, may: true); r.shot("p1.png", SelfTest.picture(301, 90)); r.shot("p2.png", SelfTest.picture(302, 90), age: 9); r.board.clearContents(); r.board.setString("mine", forType: .string)
        r.app.open(); let s = r.app.strip!; s.toggle(s.all[1]); s.toggle(s.all[0]); r.app.paste(s.picked); until(4) { !r.box.got.isEmpty }; let got = r.box.got; until(4) { r.board.string(forType: .string) == "mine" }
        ok("\(c.name), with the OK: pasted once, in order, clipboard back", got == [["p2", "p1"]] && r.board.string(forType: .string) == "mine", "\(got)")
        r.box.cursor = false; r.app.open(); r.app.strip!.toggle(r.app.strip!.all[0]); r.said = []; r.app.paste(r.app.strip!.picked); until(5) { !r.said.isEmpty }; ok("\(c.name), cursor not in the message box: copied instead", r.box.got.count == 1 && r.files.count == 1, r.said.first ?? "nothing said"); r.end() } }

// 12. A folder that is not there, or is empty
if on(2) { let d = tmp.appendingPathComponent("nofolder"), p = UserDefaults(suiteName: suite + ".nf")!, st = Store(savedFolder: d.appendingPathComponent("away"), base: d.appendingPathComponent("base"), defaults: p); ok("the screenshot folder is gone: no crash, nothing shown", st.recent().isEmpty); st.saveClipboard(png: SelfTest.picture(90, 90)); ok("clipboard ones still work", st.recent().count == 1) }

// 13. The long run: open, pick, close, again and again
func memory() -> Int { var i = task_vm_info_data_t(), n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size); let k = withUnsafeMutablePointer(to: &i) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) } }; return k == KERN_SUCCESS ? Int(i.phys_footprint) / 1_048_576 : 0 }
if on(4) { let r = Rig("long", in: claude); for i in 0..<40 { r.shot("l\(i).png", SelfTest.picture(1200, 800, text: "\(i)"), age: Double(i) * 50) }
    func round() { autoreleasepool { r.app.open(); let s = r.app.strip!; s.toggle(s.all[2]); s.look(at: s.all[1]); s.mark(s.all[1], CGRect(x: 0.2, y: 0.2, width: 0.3, height: 0.3)); r.app.close(); spin(0.01) } }
    for _ in 1...20 { round() }; let m0 = memory(), end = Date().addingTimeInterval(long); var n = 0, worst = 0; while Date() < end { worst = max(worst, ms(round)); n += 1 }; let m1 = memory()
    ok("\(n) times open and close: memory stays level", m1 - m0 < 60, "\(m0) to \(m1) MB, slowest \(worst) ms"); r.end() }

try? fm.removeItem(at: tmp); print(bad == 0 ? "ALL PASS" : "\(bad) FAILED"); exit(bad == 0 ? 0 : 1)
