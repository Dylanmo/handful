import AppKit
import Carbon.HIToolbox

/// Checks that need no permission, touch no real screenshot and never use the real clipboard: Handful --selftest
enum SelfTest {
    final class Host: StripHost {
        var log: [String] = [], peeked: Shot?, pastes = true, readsFolder = true
        func n(_ s: [Shot]) -> String { s.map { $0.url.deletingPathExtension().lastPathComponent }.joined(separator: ",") }
        func paste(_ s: [Shot]) { log.append("paste " + n(s)) }
        func copy(_ s: [Shot]) { log.append("copy " + n(s)) }
        func dropped(_ s: [Shot]) {}
        func files(for s: [Shot]) -> [URL] { s.map(\.url) }
        func peek(_ s: Shot?) { peeked = s }
        var peeking: Bool { peeked != nil }
        func close() { log.append("close") }
        func usedIn(_ s: Shot) -> String? { ["e.png", "g.png"].contains(s.url.lastPathComponent) ? "T3" : nil }
        func kept(_ s: Shot) -> Bool { s.url.lastPathComponent == "b.png" }
        func showKeys() { log.append("keys") }
        func menu(for s: Shot) -> NSMenu { NSMenu() }
    }
    /// T3 without a message box, for example in its settings.
    final class NoBox: ChatBox { override func focus(_ pid: pid_t, seconds: Double, done: @escaping (Bool) -> Void) { done(false) }; override func paste(into pid: pid_t, done: @escaping (Bool) -> Void) { fatalError("pasted into nothing") } }
    /// Something else lands on the clipboard while Handful looks for the message box.
    final class Thief: ChatBox { let board: NSPasteboard; init(_ b: NSPasteboard) { board = b }; override func focus(_ pid: pid_t, seconds: Double, done: @escaping (Bool) -> Void) { board.clearContents(); board.setString("newer", forType: .string); done(false) } }
    /// T3 as it should be: comes to the front, has a message box, takes the paste. It writes down what was on the clipboard.
    final class GoodBox: ChatBox {
        let board: NSPasteboard; var raised = 0, searched = 0, comes = true, opens = true, got: [[String]] = []
        init(_ b: NSPasteboard) { board = b }
        override func raise(_ a: NSRunningApplication, done: @escaping (Bool) -> Void) { raised += 1; done(comes) }
        override func focus(_ pid: pid_t, seconds: Double, done: @escaping (Bool) -> Void) { done(true) }
        var cursor = true
        override func typing(_ pid: pid_t, _ bundle: String, seconds: Double, done: @escaping (Bool) -> Void) { done(cursor) }
        override func search(_ pid: pid_t, done: @escaping (Bool) -> Void) { searched += 1; done(opens) }
        override func paste(into pid: pid_t, done: @escaping (Bool) -> Void) { got.append((board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []).map { $0.deletingPathExtension().lastPathComponent }); done(true) }
    }
    static let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("handful-test-\(getpid())")

    static func picture(_ w: Int, _ h: Int, noise: Bool = false, hue: CGFloat = 0.5, text: String = "") -> Data {
        let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: w * 4, bitsPerPixel: 32)!
        if noise { arc4random_buf(r.bitmapData!, w * h * 4); for i in stride(from: 3, to: w * h * 4, by: 4) { r.bitmapData![i] = 255 } }
        else {
            NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r)
            NSColor(hue: hue, saturation: 0.35, brightness: 0.95, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: w, height: h).fill()
            NSColor.white.setFill(); NSRect(x: w / 8, y: h / 8, width: w * 3 / 4, height: h * 3 / 4).fill()
            Look.text(text, CGFloat(h) / 5, .bold, .black).draw(at: NSPoint(x: w / 6, y: h / 3)); NSGraphicsContext.restoreGraphicsState()
        }
        return r.representation(using: .png, properties: [:])!
    }
    static func file(_ folder: URL, _ name: String, _ data: Data, age: TimeInterval, from now: Date) -> URL {
        let u = folder.appendingPathComponent(name); try! data.write(to: u)
        try! FileManager.default.setAttributes([.creationDate: now.addingTimeInterval(-age), .modificationDate: now.addingTimeInterval(-age)], ofItemAtPath: u.path); return u
    }

    static func run() -> Never {
        _ = NSApplication.shared; setbuf(stdout, nil)      // so the last line is there when a check crashes
        var bad = 0
        func ok(_ n: String, _ c: Bool) { print((c ? "PASS " : "FAIL ") + n); if !c { bad += 1 } }
        let fm = FileManager.default, saved = tmp.appendingPathComponent("saved"); try! fm.createDirectory(at: saved, withIntermediateDirectories: true)
        let suite = "handful.test.\(getpid())", defs = UserDefaults(suiteName: suite)!
        let store = Store(savedFolder: saved, base: tmp.appendingPathComponent("base"), defaults: defs)
        let now = Calendar.current.date(bySettingHour: 15, minute: 0, second: 0, of: Date())!, small = picture(80, 50)

        // Clipboard: pictures yes, text and web pictures no
        func T(_ s: String...) -> [NSPasteboard.PasteboardType] { s.map { .init($0) } }
        ok("bare picture counts as screenshot", ClipboardWatcher.isScreenshot(T("public.png")) && ClipboardWatcher.isScreenshot(T("public.tiff", "public.png")))
        ok("text, files and web pictures do not", ![T("public.utf8-plain-text"), T("public.file-url", "public.png"), T("public.html", "public.png")].contains { ClipboardWatcher.isScreenshot($0) })
        let board = NSPasteboard(name: .init(suite)); board.clearContents()
        let w = ClipboardWatcher(board: board); var got = 0; w.onPicture = { _ in got += 1 }
        func spin(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
        board.clearContents(); board.setData(small, forType: .png); w.check(); spin(0.2); ok("new clipboard picture is caught", got == 1)
        w.check(); spin(0.1); ok("same picture is caught once", got == 1)
        board.clearContents(); board.setString("secret", forType: .string); w.check(); spin(0.1); ok("text is left alone", got == 1)

        // A screenshot from a moment ago is there before the timer has looked
        board.clearContents(); board.setData(picture(81, 50), forType: .png); w.check(now: true); ok("⌥⇧S right after a screenshot already sees it", got == 2)
        let tiff = NSBitmapImageRep(data: picture(82, 50))!.tiffRepresentation!; board.clearContents(); board.setData(tiff, forType: .tiff); w.check(); w.check(now: true); ok("also while it is still being converted", got == 3); spin(0.3); ok("and then not a second time", got == 3)
        board.clearContents(); w.check(); board.setData(picture(85, 50), forType: .png); w.check(); ok("looking just before the picture lands does not miss it", got == 4)
        got = 1

        // Two adds in a row are one loan of the clipboard
        let loan = Loan(board); board.clearContents(); board.setString("my text", forType: .string); let l1 = loan.take([tmp.appendingPathComponent("x.png")]), l2 = loan.take([tmp.appendingPathComponent("y.png")])
        ok("the first turn does not give back too early", !loan.giveBack(l1) && loan.running); ok("two adds in a row: your own clipboard comes back", loan.giveBack(l2) && board.string(forType: .string) == "my text")
        let l3 = loan.take([tmp.appendingPathComponent("x.png")]); board.clearContents(); board.setString("newer", forType: .string); ok("something you copied meanwhile stays", !loan.giveBack(l3) && board.string(forType: .string) == "newer")
        let l4 = loan.take([tmp.appendingPathComponent("x.png")]), l5 = loan.take([tmp.appendingPathComponent("y.png")]); loan.leave(l4); ok("a first turn that fails does not spoil the second", loan.giveBack(l5) && board.string(forType: .string) == "newer")
        w.ignoreCurrent()

        // Paste: several files, in order, and the old clipboard comes back
        let trio = ["1", "2", "3"].map { file(tmp, "\($0).png", small, age: 0, from: now) }
        board.clearContents(); board.setString("old text", forType: .string); let old = Paster.snapshot(board)
        Paster.write(trio, to: board); w.ignoreCurrent(); w.check(); spin(0.1)
        ok("three files on the clipboard, in order", (board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL])?.map(\.lastPathComponent) == ["1.png", "2.png", "3.png"])
        ok("does not catch its own paste", got == 1)
        Paster.restore(old, to: board); ok("old clipboard comes back", board.string(forType: .string) == "old text"); board.releaseGlobally()

        // Where the Mac saves screenshots
        func at(_ s: [String: String]) -> String { Store.screenshotFolder { s[$0] }.path }
        ok("the newer folder setting wins, the older one still works, else the Desktop", at(["location-screenshot": "/tmp/new", "location": "/tmp/old"]) == "/tmp/new" && at(["location": "/tmp/old"]) == "/tmp/old" && at([:]) == NSHomeDirectory() + "/Desktop")

        // Storage
        let u = store.saveClipboard(png: small)!, u2 = store.saveClipboard(png: small)!
        let year = Calendar(identifier: .gregorian).component(.year, from: Date())
        ok("name has the normal year, not the Thai one", u.lastPathComponent.hasPrefix("Clipboard \(year)-")); ok("the same picture twice is kept once", u.lastPathComponent == u2.lastPathComponent && store.recent().count == 1)
        let u3 = store.saveClipboard(png: picture(83, 50))!, u4 = store.saveClipboard(png: picture(84, 50))!; ok("two in one second both stay", u3 != u4 && u3 != u); try! fm.removeItem(at: u3); try! fm.removeItem(at: u4)
        try! fm.removeItem(at: u)
        _ = file(saved, "Screenshot 2569-12-18.png", small, age: 9 * 86400, from: now); _ = file(saved, "a.png", small, age: 60, from: now); _ = file(saved, "film.mov", small, age: 5, from: now)
        ok("sorted by time, not by name; no films", store.recent().map(\.url.lastPathComponent) == ["a.png", "Screenshot 2569-12-18.png"])
        let desk = tmp.appendingPathComponent("Desktop"); try! fm.createDirectory(at: desk, withIntermediateDirectories: true)
        let real = file(desk, "shot.png", small, age: 20, from: now); _ = file(desk, "holiday.png", small, age: 10, from: now); setxattr(real.path, "com.apple.metadata:kMDItemIsScreenCapture", "1", 1, 0, 0)
        ok("on the Desktop only real screenshots count", Store(savedFolder: desk, base: tmp.appendingPathComponent("base2"), defaults: defs).recent().map(\.url.lastPathComponent) == ["shot.png"])
        let c1 = file(store.clipFolder, "old.png", small, age: 2.1 * 86400, from: now), c2 = file(store.clipFolder, "young.png", small, age: 1.9 * 86400, from: now), c3 = file(store.clipFolder, "keep.png", small, age: 1.8 * 86400, from: now)
        store.keep(store.recent().first { $0.url.lastPathComponent == "keep.png" }!)
        ok("Keep moves it out of the clean-up", store.recent().contains { $0.url.lastPathComponent == "keep.png" && store.isKept($0) })
        let gone = store.tidy(now: now.addingTimeInterval(3600)) { try? fm.removeItem(at: $0) }
        ok("after 2 days only the clipboard one goes", gone == 1 && !fm.fileExists(atPath: c1.path) && fm.fileExists(atPath: c2.path) && !fm.fileExists(atPath: c3.path))
        ok("kept and saved ones stay", Set(store.recent().map(\.url.lastPathComponent)) == ["a.png", "Screenshot 2569-12-18.png", "young.png", "keep.png"])
        store.markUsed([store.recent()[0]], app: "T3"); ok("remembers it was used in T3", store.usedIn(store.recent()[0]) == "T3" && store.usedIn(store.recent()[1]) == nil)

        // Limits
        let big = file(tmp, "big.png", picture(2100, 2100, noise: true), age: 0, from: now), n = try! big.resourceValues(forKeys: [.fileSizeKey]).fileSize!
        let cache = tmp.appendingPathComponent("cache"), one = Store.fitted([Shot(url: big, date: now, bytes: n, fromClipboard: false)], cache: cache)[0]
        ok("over 10 MB (\(n / 1_048_576) MB) gets a copy that fits", n > Limits.image && one != big && (try! one.resourceValues(forKeys: [.fileSizeKey]).fileSize!) <= Limits.image)
        ok("the original is untouched", (try! big.resourceValues(forKeys: [.fileSizeKey]).fileSize!) == n)
        ok("under 10 MB goes in as it is", Store.fitted([Shot(url: trio[0], date: now, bytes: small.count, fromClipboard: true)], cache: cache) == [trio[0]])
        let nine = file(tmp, "nine.png", picture(1650, 1650, noise: true), age: 0, from: now), m = try! nine.resourceValues(forKeys: [.fileSizeKey]).fileSize!
        let pile = Store.fitted(Array(repeating: Shot(url: nine, date: now, bytes: m, fromClipboard: false), count: 10), cache: cache)
        ok("ten of \(m / 1_048_576) MB fit in 80 MB", m <= Limits.image && m * 10 > Limits.message && pile.map { try! $0.resourceValues(forKeys: [.fileSizeKey]).fileSize! }.reduce(0, +) <= Limits.message)

        // Found by the use cases, 30 Dec 2026
        let odd = tmp.appendingPathComponent("odd"); try! fm.createDirectory(at: odd, withIntermediateDirectories: true); let stOdd = Store(savedFolder: odd, base: tmp.appendingPathComponent("base6"), defaults: defs)
        let here = file(odd, "here.png", small, age: 3, from: now), away6 = file(odd, "away.png", small, age: 2, from: now); _ = file(odd, "empty.png", Data(), age: 1, from: now)
        ok("an empty file is not shown", stOdd.recent().map(\.url.lastPathComponent) == ["away.png", "here.png"])
        let two = stOdd.recent(); try! fm.removeItem(at: away6); let b6 = NSPasteboard(name: .init(suite + ".odd")); b6.clearContents(); b6.setString("mine", forType: .string)
        let app6 = App(store: stOdd, prefs: defs, board: b6, chat: NoBox(), cache: cache); var said6: [String] = []; app6.onSay = { said6.append($0) }; func wait6() { let t = Date(); while said6.isEmpty, Date().timeIntervalSince(t) < 5 { spin(0.02) } }
        app6.copy([two[0]]); wait6(); ok("thrown away meanwhile: it says so, your clipboard stays", said6 == ["That screenshot was moved or deleted."] && b6.string(forType: .string) == "mine"); said6 = []
        app6.copy(two); wait6(); ok("two picked, one thrown away: the other one goes, and it says so", said6 == ["1 of 2 copied. Press ⌘V to paste."] && (b6.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL])?.map(\.lastPathComponent) == ["here.png"]); b6.releaseGlobally()
        // A folder macOS keeps closed is not an empty folder
        let shut = tmp.appendingPathComponent("shut"); try! fm.createDirectory(at: shut, withIntermediateDirectories: true); let stShut = Store(savedFolder: shut, base: tmp.appendingPathComponent("base7"), defaults: defs), appShut = App(store: stShut, prefs: defs, board: b6, chat: NoBox(), cache: cache); var saidShut: [String] = []; appShut.onSay = { saidShut.append($0) }
        appShut.addNewest(); try! fm.setAttributes([.posixPermissions: 0], ofItemAtPath: shut.path); let closed7 = stShut.blocked && !appShut.readsFolder; appShut.addNewest(); try! fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: shut.path)
        ok("no screenshots, or not allowed to look: two different messages", closed7 && !stShut.blocked && saidShut.first == "No screenshots yet" && saidShut.count == 2 && saidShut[1].hasPrefix("Handful can't read your screenshot folder."))
        let was = Thumbs.load(here, side: 640); _ = file(odd, "here.png", picture(120, 40), age: 0, from: now.addingTimeInterval(9)); ok("changed in Markup: the strip shows the new picture", Thumbs.load(here, side: 640) !== was && Thumbs.pixels(here) == NSSize(width: 120, height: 40))
        let heic = NSMutableData(), hd = CGImageDestinationCreateWithData(heic, "public.heic" as CFString, 1, nil); if let hd { CGImageDestinationAddImage(hd, NSBitmapImageRep(data: picture(640, 400))!.cgImage!, nil); CGImageDestinationFinalize(hd) }
        let hu = file(odd, "h.heic", heic as Data, age: 0, from: now), hout = Store.fitted([Shot(url: hu, date: now, bytes: heic.length, fromClipboard: false)], cache: cache)[0]; ok("a HEIC goes into a chat as PNG, in full size", hout.pathExtension == "png" && Thumbs.pixels(hout) == NSSize(width: 640, height: 400))
        let longName = file(odd, String(repeating: "é", count: 120) + ".png", small, age: 0, from: now); ok("a very long name keeps its box", Marks.copy(Shot(url: longName, date: now, bytes: small.count, fromClipboard: false), [CGRect(x: 0.1, y: 0.1, width: 0.5, height: 0.5)], to: cache) != nil)

        // The whole way to T3, with a clipboard of its own and a T3 without a message box
        let b2 = NSPasteboard(name: .init(suite + ".app")); b2.clearContents(); b2.setString("mine", forType: .string)
        let cache2 = tmp.appendingPathComponent("cache2"), app = App(store: store, prefs: defs, board: b2, chat: NoBox(), cache: cache2); var said: [String] = []; app.onSay = { said.append($0) }
        let heavy = Shot(url: big, date: now, bytes: n, fromClipboard: false), t0 = Date(); app.send([heavy], to: getpid(), "T3", chatty: true); let took = Date().timeIntervalSince(t0)
        ok("a picture over 10 MB does not hold up the strip (\(Int(took * 1000)) ms)", took < 0.1 && said.isEmpty)
        let wait = Date(); while said.isEmpty, Date().timeIntervalSince(wait) < 15 { spin(0.05) }
        let on2 = b2.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
        ok("no message box: it says so, and the picture stays copied", said == ["No message box found. Open a chat, then press ⌘V."] && on2?.count == 1 && on2?[0].deletingLastPathComponent().lastPathComponent == "cache2" && store.usedIn(heavy) == nil)
        let thief = App(store: store, prefs: defs, board: b2, chat: Thief(b2), cache: cache2); var saidT: [String] = []; thief.onSay = { saidT.append($0) }; thief.send([heavy], to: getpid(), "T3", chatty: true); let waitT = Date(); while saidT.isEmpty, Date().timeIntervalSince(waitT) < 15 { spin(0.05) }
        ok("you copied something else meanwhile: it does not say ⌘V, and yours stays", saidT == [App.changed] && b2.string(forType: .string) == "newer")

        said = []; let t9 = Date(); app.copy([heavy]); let took9 = Date().timeIntervalSince(t9), quiet = said.isEmpty, w9 = Date(); while said.isEmpty, Date().timeIntervalSince(w9) < 15 { spin(0.05) }
        ok("copying a big one does not hold up the strip either (\(Int(took9 * 1000)) ms)", took9 < 0.1 && quiet && said == ["Copied. Press ⌘V to paste."])
        b2.releaseGlobally()
        let fresh = Store.tidyCopies(cache), later = Store.tidyCopies(cache, now: Date().addingTimeInterval(4000)); ok("the smaller copies do not stay behind", fresh == 0 && later > 0 && (try! fm.contentsOfDirectory(atPath: cache.path)).isEmpty && fm.fileExists(atPath: big.path))

        // The strip
        func shot(_ s: String, _ min: Double) -> Shot { Shot(url: tmp.appendingPathComponent(s + ".png"), date: now.addingTimeInterval(-min * 60), bytes: 1, fromClipboard: true) }
        let shots = [shot("a", 1), shot("b", 20), shot("c", 21), shot("d", 22), shot("e", 60), shot("f", 90), shot("g", 1500)]
        let g = Store.groups(shots, now: now)
        ok("groups: just now, a series, this afternoon, yesterday", g.map(\.title) == ["Just now", "14:38", "This afternoon", "Yesterday"] && g.map(\.burst) == [false, true, false, false])
        let host = Host(), s = Strip(width: 900, host: host); s.show(shots, now: now)
        func key(_ c: UInt16, _ f: NSEvent.ModifierFlags = []) { s.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: f, timestamp: 0, windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: c)!) }
        key(36); ok("Return alone pastes the newest", host.log.last == "paste a")
        s.toggle(shots[4]); s.toggle(shots[0]); key(36); ok("pastes in the order you picked", host.log.last == "paste e,a")
        s.toggle(shots[4]); ok("click again takes it out", s.picked == [shots[0]]); s.clear()
        s.pickAll(g[1]); key(36); ok("Pick all follows the time they were taken", host.log.last == "paste d,c,b"); s.clear()
        s.toggle(shots[1]); s.toggle(shots[4], range: true); ok("shift-click takes the row", s.picked.count == 4); s.clear()
        s.show(shots, now: now); key(124); key(49); ok("Space looks at the one in focus", host.peeked == shots[1]); key(53); ok("Esc first closes the preview", host.peeked == nil && host.log.last != "close"); key(53); ok("then the strip", host.log.last == "close")
        key(124, .shift); ok("shift and arrow picks", s.picked == [shots[1], shots[2]]); key(8, .command); ok("Command C copies", host.log.last == "copy b,c")

        // Keep moves the file, the pick stays
        s.show(shots, now: now); s.clear(); s.toggle(shots[1]); s.toggle(shots[0]); let kept = Shot(url: tmp.appendingPathComponent("kept/b.png"), date: shots[1].date, bytes: 1, fromClipboard: true)
        s.moved(shots[1], to: kept); s.show([shots[0], kept] + shots[2...], now: now); ok("Keep does not take away your pick", s.picked == [kept, shots[0]]); s.clear(); s.show(shots, now: now)
        // Words that are true: without permission for an app it is a copy
        func pills(_ v: NSView) -> [String] { v.subviews.flatMap { [($0 as? Pill)?.accessibilityLabel()].compactMap { $0 } + pills($0) } }
        s.toggle(shots[0]); let inChat = pills(s); host.pastes = false; s.clear(); s.toggle(shots[0]); let inMail = pills(s)
        ok("says Add in T3, and Copy where you paste yourself", inChat.contains("Add 1 ↩") && inMail.contains("Copy 1 ↩") && !inMail.contains("Copy") && !inMail.contains { $0.hasPrefix("Paste") }); host.pastes = true; s.clear()
        // Space held down a little long
        let hold = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, characters: " ", charactersIgnoringModifiers: " ", isARepeat: true, keyCode: 49)!
        key(49); s.keyDown(with: hold); ok("Space held down does not flicker", host.peeked != nil); host.peeked = nil; s.clear()
        // Pictures that were loaded before are there without a grey moment
        let quick = file(tmp, "quick.png", small, age: 0, from: now); ok("not loaded yet", Thumbs.ready(quick, side: Card.side) == nil); _ = Thumbs.load(quick, side: Card.side); ok("a picture seen before is there at once", Thumbs.ready(quick, side: Card.side) != nil)

        // Every other key
        s.show(shots, now: now); s.clear(); key(2); key(0); ok("letters pick: D then A", s.picked == [shots[2], shots[0]]); key(2); ok("the same letter takes it out", s.picked == [shots[0]])
        key(3, .option); ok("Option still held down after ⌥S does not matter", s.picked == [shots[0], shots[3]]); s.clear()
        key(1, .shift); ok("Shift and a letter adds straight away", host.log.last == "paste b")
        key(37); ok("a letter without a screenshot does nothing", s.picked.isEmpty)
        key(0, .command); ok("Command A picks the whole series", s.picked == [shots[3], shots[2], shots[1]]); key(51); ok("Backspace only empties the picks", s.picked.isEmpty && s.all.count == shots.count)
        key(124); key(124); key(126); ok("arrows walk, up picks", s.picked == [shots[2]]); key(44); ok("? shows the keys", host.log.last == "keys"); s.clear()

        // Real mouse events on a real card
        let win = Panel(size: s.frame.size); win.contentView = s; s.layoutSubtreeIfNeeded()
        func cards(_ v: NSView) -> [Card] { v.subviews.flatMap { ($0 as? Card).map { [$0] } ?? cards($0) } }
        func press(_ i: Int, _ n: Int, _ f: NSEvent.ModifierFlags = [], eye: Bool = false) {
            let c = cards(s).first { $0.shot == shots[i] }!, at = c.convert(eye ? NSPoint(x: c.eye.midX, y: c.eye.midY) : NSPoint(x: c.picture.minX + 8, y: c.picture.midY), to: nil)
            for k in 1...n { for t in [NSEvent.EventType.leftMouseDown, .leftMouseUp] { let e = NSEvent.mouseEvent(with: t, location: at, modifierFlags: f, timestamp: 0, windowNumber: win.windowNumber, context: nil, eventNumber: 0, clickCount: k, pressure: 1)!; t == .leftMouseDown ? c.mouseDown(with: e) : c.mouseUp(with: e) } }
        }
        press(2, 2); ok("double-click adds that one", host.log.last == "paste c"); s.clear()
        press(4, 1); press(0, 1); press(2, 2); ok("double-click takes along what was picked", host.log.last == "paste e,a,c"); s.clear()
        press(4, 1); press(0, 1); press(4, 2); ok("double-click on a picked one keeps the order", host.log.last == "paste e,a"); s.clear()
        // The way macOS delivers keys: through the window
        win.makeFirstResponder(s); func send(_ c: UInt16, _ ch: String) { win.sendEvent(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: win.windowNumber, context: nil, characters: ch, charactersIgnoringModifiers: ch, isARepeat: false, keyCode: c)!) }
        send(49, " "); ok("Space through the window opens the preview", host.peeked != nil); send(53, "\u{1b}"); ok("Esc closes it", host.peeked == nil && host.log.last != "close"); send(53, "\u{1b}"); ok("Esc again closes the strip", host.log.last == "close"); s.clear()
        host.log.append("-"); key(13, .command); ok("Command W closes too", host.log.last == "close")
        let before = host.log.count; press(3, 1); ok("one click only picks", s.picked == [shots[3]] && host.log.count == before); s.clear()
        press(3, 1, eye: true); ok("the looking glass looks, and does not pick", host.peeked == shots[3] && s.picked.isEmpty); host.peeked = nil

        // 1. New ones first. Used in this list: e and g
        s.clear(); let marks = cards(s).map { ($0.letter ?? "-") }; ok("a used one gives its letter to the next", marks == ["A", "S", "D", "F", "-", "G", "-"])
        ok("a used one is small, a new one is not", cards(s)[4].picture.height == 40 && cards(s)[5].picture.height == 72 && Card.shape(NSSize(width: 390, height: 780), used: true) == NSSize(width: 20, height: 40))
        key(5); ok("letter G picks f, not e", s.picked == [shots[5]]); s.clear()
        ok("new is: since the last one you used, and not older than half an hour", s.fresh == [shots[0], shots[1], shots[2], shots[3]] && Store.fresh(shots, now: now.addingTimeInterval(600)) { _ in false } == [shots[0]] && Store.fresh(shots, now: now) { $0 == shots[1] } == [shots[0]] && Store.fresh(shots, now: now) { $0 == shots[0] }.isEmpty)
        ok("the button counts them", pills(s).contains("Add 4 new ⇧↩")); key(36, .shift); ok("⇧↩ adds everything new, in the order you took it", host.log.last == "paste d,c,b,a")
        s.toggle(shots[5]); s.toggle(shots[1]); key(36, .shift); ok("what you picked goes first, nothing goes twice", host.log.last == "paste f,b,d,c,a"); s.clear()
        let olds = [shots[4], shots[5], shots[6]]; s.show(olds, now: now); host.log.append("-"); key(36); key(36, .shift); ok("nothing new: Return does not send an old one again", host.log.last == "-" && !cards(s).contains { $0.focused } && !pills(s).contains { $0.contains("new") })
        key(124); ok("the first arrow then stands on the first one", cards(s)[0].focused); key(36); ok("and Return adds that, because you chose it", host.log.last == "paste e"); s.clear()
        s.show([shots[6]], now: now); key(0); ok("only used ones: no letters", s.picked.isEmpty && cards(s)[0].letter == nil); s.show(shots, now: now); s.clear()

        // 1. A picture you pasted in T3 yourself
        let mineDir = tmp.appendingPathComponent("t3"), clips = tmp.appendingPathComponent("base3"); try! fm.createDirectory(at: mineDir, withIntermediateDirectories: true)
        let st3 = Store(savedFolder: tmp.appendingPathComponent("none"), base: clips, defaults: defs)
        let p1 = picture(90, 60, noise: true), p2 = picture(91, 60, noise: true), twin = Data(p1.reversed())
        let f1 = file(st3.clipFolder, "one.png", p1, age: 99, from: Date()), f2 = file(st3.clipFolder, "two.png", p2, age: 100, from: Date()); _ = file(mineDir, "x1.png", p1, age: 20, from: Date()); _ = file(mineDir, "x2.png", p2, age: 5000, from: Date())
        ok("finds the picture you pasted yourself, not one from before", Store.pasted(st3.recent(), in: mineDir).map(\.url.lastPathComponent) == [f1.lastPathComponent])
        try! twin.write(to: mineDir.appendingPathComponent("x1.png")); ok("the same size is not enough", Store.pasted(st3.recent(), in: mineDir).isEmpty && Store.pasted(st3.recent(), in: tmp.appendingPathComponent("nowhere")).isEmpty)
        _ = file(mineDir, "x3.png", p1, age: 20, from: Date())
        let b3 = NSPasteboard(name: .init(suite + ".away")), good = GoodBox(b3), away = App(store: st3, prefs: defs, board: b3, chat: good, cache: tmp.appendingPathComponent("cache3"), sent: mineDir); var told: [String] = []; away.onSay = { told.append($0) }
        var ready = false; away.findPasted { ready = true }; let w3 = Date(); while !ready, Date().timeIntervalSince(w3) < 5 { spin(0.02) }
        ok("and then it counts as used", st3.usedIn(st3.recent()[0]) == "T3" && st3.usedIn(st3.recent()[1]) == nil)
        st3.saveClipboard(png: p1); ok("copied again: it is new again", st3.usedIn(st3.recent()[0]) == nil && st3.recent()[0].url.lastPathComponent == f1.lastPathComponent)

        let boxed = tmp.appendingPathComponent("copies"), ones = st3.recent().filter { $0.url.lastPathComponent == "two.png" }, mk = Marks.copy(ones[0], [CGRect(x: 0.2, y: 0.2, width: 0.4, height: 0.4)], to: boxed)!
        _ = file(mineDir, "x4.png", try! Data(contentsOf: mk.url), age: 5, from: Date()); ok("a picture with boxes that you pasted yourself counts too", Store.pasted(ones, in: mineDir).isEmpty && Store.pasted(ones, in: mineDir, copies: boxed) == ones); try! fm.removeItem(at: mineDir.appendingPathComponent("x4.png"))

        // 2. ⌥⇧S from another app. T3 is played by this test itself
        func name(_ u: URL) -> String { u.deletingPathExtension().lastPathComponent }
        func settle(_ n: Int) { let t = Date(); while good.got.count + told.count < n, Date().timeIntervalSince(t) < 5 { spin(0.02) } }
        b3.clearContents(); b3.setString("mine", forType: .string); away.watcher.ignoreCurrent()
        ok("it looks for T3 itself, not for the app in front", away.t3App()?.processIdentifier == NSRunningApplication.runningApplications(withBundleIdentifier: App.t3).first?.processIdentifier && away.inFront()?.processIdentifier == NSWorkspace.shared.frontmostApplication?.processIdentifier)
        let me = NSRunningApplication.current; away.inFront = { me }; away.t3App = { me }; away.may = { _ in true }
        away.addNewest(); settle(1); ok("⌥⇧S in another app: T3 comes to the front and gets everything new, oldest first", good.raised == 1 && good.got == [[name(f2), name(f1)]] && told.isEmpty)
        spin(1.7); ok("your clipboard is back after that", b3.string(forType: .string) == "mine")
        away.addNewest(); settle(2); ok("nothing new: it says so, and T3 stays where it is", told == ["No new screenshots to add."] && good.raised == 1); told = []; good.got = []
        let f4 = st3.saveClipboard(png: picture(92, 60))!; good.comes = false; away.addNewest(); settle(1); ok("T3 does not come: the picture is copied", told == ["Couldn't switch to T3 Code. Go there and press ⌘V."] && good.got.isEmpty && st3.usedIn(st3.recent()[0]) == nil); told = []; good.comes = true
        // One key: a screenshot straight into the chat
        var asked2: [Bool] = [], shotsTaken = 0, picture9: Data? = picture(93, 60); away.askShoot = { asked2.append($0) }; away.mayShoot = { false }; away.capture = { to, done in shotsTaken += 1; if let p = picture9 { try! p.write(to: to) }; done() }
        away.shoot(); away.shoot(); ok("without the OK: macOS asks first, after that the right page opens, and nothing is taken", asked2 == [false, true] && shotsTaken == 0 && told.count == 2); told = []; good.got = []; let raisedBefore = good.raised
        away.mayShoot = { true }; b3.clearContents(); b3.setString("mine", forType: .string); away.watcher.ignoreCurrent(); away.shoot(); settle(1); let first9 = st3.recent()[0]
        ok("⌥X: the new screenshot goes straight into the chat, only that one", good.got == [[name(first9.url)]] && good.raised == raisedBefore + 1 && told.isEmpty && (try! Data(contentsOf: first9.url)) == picture9 && st3.usedIn(first9) == "T3"); spin(1.7); ok("and your clipboard stays yours", b3.string(forType: .string) == "mine")
        picture9 = nil; let many = st3.recent().count; away.shoot(); spin(0.3); ok("stopped with Esc: nothing happens", good.got.count == 1 && told.isEmpty && st3.recent().count == many)
        ok("no letter from the strip is used with Option alone", !Strip.letters.contains { Combo(key: Int($0.0), mods: Combo.shoot.mods) == .shoot }); told = []; good.got = []
        let other11 = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first!; var looks = 0; away.inFront = { looks += 1; return looks == 2 ? other11 : me }; let raised11 = good.raised
        picture9 = picture(98, 60); away.shoot(); settle(1); ok("another app takes the front back: T3 comes once more, and it goes in once", good.raised == raised11 + 2 && good.got.count == 1 && told.isEmpty); spin(1.7); good.got = []
        away.inFront = { other11 }; picture9 = picture(99, 60); away.shoot(); settle(1); ok("it keeps doing that: copied, never into the other app", good.got.isEmpty && told == ["T3 Code didn't stay in front. Go there and press ⌘V."]); away.inFront = { me }; told = []
        // The other one: copied, and you choose the chat
        func onBoard() -> [String] { ((b3.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []).map(name) }
        let raised10 = good.raised; picture9 = picture(95, 60); away.shoot(choose: true); settle(1); let s10 = st3.recent()[0]
        ok("⌥⇧X: T3 comes with its search, and nothing goes into the chat that is open", good.raised == raised10 + 1 && good.searched == 1 && good.got.isEmpty && told == ["Copied. Choose a chat, then press ⌘V."]); spin(1.7)
        ok("the screenshot stays on the clipboard for you, and is still new", onBoard() == [name(s10.url)] && (try! Data(contentsOf: s10.url)) == picture9 && st3.usedIn(s10) == nil)
        _ = file(mineDir, "x5.png", picture9!, age: 0, from: Date()); var seen10 = false; away.findPasted { seen10 = true }; let w10 = Date(); while !seen10, Date().timeIntervalSince(w10) < 5 { spin(0.02) }; ok("after your ⌘V it counts as used", st3.usedIn(s10) == "T3"); told = []
        good.opens = false; picture9 = picture(96, 60); away.shoot(choose: true); settle(1); ok("the search did not open: still copied, and it says what to do", told == ["Copied. Go to a chat, then press ⌘V."] && onBoard() == [name(st3.recent()[0].url)]); told = []; good.opens = true
        good.comes = false; picture9 = picture(97, 60); away.shoot(choose: true); settle(1); ok("T3 does not come: still copied", told == ["Couldn't switch to T3 Code. Go there and press ⌘V."] && good.searched == 2 && onBoard() == [name(st3.recent()[0].url)]); told = []; good.comes = true
        picture9 = nil; let c10 = b3.changeCount; away.shoot(choose: true); spin(0.3); ok("⌥⇧X stopped with Esc: your clipboard is not touched", b3.changeCount == c10 && told.isEmpty && good.searched == 2)
        ok("a search field is not a message box", ChatBox.isSearch(kAXTextFieldRole) && ChatBox.isSearch(kAXComboBoxRole) && ChatBox.isSearch(kAXStaticTextRole) && !ChatBox.isSearch(kAXTextAreaRole) && !ChatBox.isSearch(nil))
        st3.markUsed(st3.recent(), app: "T3")
        away.running = { _ in nil }; away.t3App = { nil }; st3.saveClipboard(png: picture(94, 60)); away.addNewest(); settle(1); ok("T3 is not open: the same", told == ["T3 Code is not open. Open it, then press ⌘V."] && (b3.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL])?.map(name) == [name(st3.recent()[0].url)] && f4 != st3.recent()[0].url); told = []

        // 2b. The other chat apps
        ok("knows the four apps, both ChatGPT apps, and not a browser", ChatApp.of("com.anthropic.claudefordesktop")?.name == "Claude" && ChatApp.of("com.openai.codex")?.name == "ChatGPT" && ChatApp.of("com.openai.chat")?.name == "ChatGPT" && ChatApp.of("com.google.GeminiMacOS")?.name == "Gemini" && ChatApp.of(App.t3) == .t3 && ChatApp.of("com.google.Chrome") == nil && ChatApp.of(nil) == nil)
        let claude = ChatApp.all[1], gemini = ChatApp.all[3]
        ok("offers only what is on this Mac", ChatApp.all[2].here { $0 == "com.openai.chat" } == "com.openai.chat" && gemini.here { _ in false } == nil)
        ok("a picture of 11 MB goes to ChatGPT as it is, and smaller to T3 and Claude", { let u = file(tmp, "eleven.png", picture(2200, 2200, noise: true), age: 0, from: now), b = try! u.resourceValues(forKeys: [.fileSizeKey]).fileSize!, x = Shot(url: u, date: now, bytes: b, fromClipboard: false), c = tmp.appendingPathComponent("cache5"); return b > Limits.image && b < ChatApp.all[2].image && App.files([x], [:], for: ChatApp.all[2], cache: c) == [u] && App.files([x], [:], for: claude, cache: c) != [u] && App.files([x], [:], for: .t3, cache: c) != [u] && App.files([x], [:], for: nil, cache: c) == [u] }())
        good.got = []; away.known = { _ in claude }; let n1 = st3.saveClipboard(png: picture(89, 60))!; away.addNewest(); settle(1)
        ok("in Claude, without T3: ⌥⇧S puts the newest in Claude", good.got == [[name(n1)]] && told.isEmpty && st3.usedIn(st3.recent()[0]) == "Claude"); spin(1.7); good.got = []
        good.cursor = false; let n2 = st3.saveClipboard(png: picture(88, 60))!; away.addNewest(); settle(1)
        ok("no cursor in the message box: nothing is pasted, it stays on the clipboard and stays new", good.got.isEmpty && told == ["Not added yet. Click in the message box, then press ⌘V."] && onBoard() == [name(n2)] && st3.usedIn(st3.recent()[0]) == nil); told = []; good.cursor = true
        away.may = { _ in false }; away.addNewest(); settle(1)
        ok("without permission: it copies, and no window about permissions", good.got.isEmpty && told == ["Copied. Press ⌘V to paste."] && onBoard() == [name(n2)] && away.guide == nil); told = []
        away.known = { _ in nil }; away.hasT3 = { false }; let n3 = st3.saveClipboard(png: picture(87, 60))!; away.addNewest(); settle(1)
        ok("never had T3: its name is not used", told == ["Copied. Press ⌘V to paste."] && onBoard() == [name(n3)]); told = []
        // The chat you used last. Finder plays Claude here, and this test plays T3
        away.hasT3 = { true }; away.t3App = { me }; away.running = { $0 == claude.bundles[0] ? other11 : nil }; away.lastChat = claude.bundles[0]; good.comes = true; good.raised = 0; good.searched = 0; good.got = []
        st3.markUsed(st3.recent(), app: "T3"); let n4 = st3.saveClipboard(png: picture(86, 60))!; away.inFront = { me }; away.addNewest(); settle(1)
        ok("from another app: to the chat you used last, also when T3 is open", away.destination()?.chat == claude && good.raised == 1 && good.got.isEmpty && told == ["Copied. Press ⌘V to paste."] && onBoard().last == name(n4)); told = []
        picture9 = picture(100, 60); away.shoot(); settle(1); ok("⌥X goes there too", good.raised == 2 && told == ["Copied. Press ⌘V to paste."] && onBoard() == [name(st3.recent()[0].url)]); told = []
        picture9 = picture(101, 60); away.link = { _ in false }; away.shoot(choose: true); settle(1); ok("⌥⇧X there: you go to a chat yourself, no T3 search", good.raised == 3 && good.searched == 0 && told == ["Copied. Go to a chat, then press ⌘V."]); told = []
        var went = ""; away.link = { went = $0.absoluteString; return true }; picture9 = picture(103, 60); away.shoot(choose: true); settle(1); ok("or with Claude's own link in an empty chat", went.hasPrefix("claude://") && good.raised == 3 && told == ["Copied. Press ⌘V in the new Claude chat."] && onBoard() == [name(st3.recent()[0].url)]); told = []
        away.may = { _ in true }; away.inFront = { other11 }; picture9 = picture(102, 60); away.shoot(); settle(1); ok("with permission for that app it goes in by itself", good.got == [[name(st3.recent()[0].url)]] && told.isEmpty && st3.usedIn(st3.recent()[0]) != nil); spin(1.7); good.got = []
        away.lastChat = App.t3; away.inFront = { me }; ok("T3 used last: to T3", away.destination()?.chat == .t3); away.t3App = { nil }; ok("T3 closed meanwhile: to the chat app that is open", away.destination()?.chat == claude); away.running = { _ in nil }; ok("none open: nowhere, so it only copies", away.destination() == nil); told = []; away.may = { _ in false }
        ok("says it when Gemini may not take them all", gemini.note(10) == "" && gemini.note(11) == " Gemini may take only 10 at a time." && ChatApp.all[2].note(20) == "" && ChatApp.all[2].note(21) == " ChatGPT may take only 20 at a time."); b3.releaseGlobally()

        // 3. Boxes with a number
        let area = NSRect(x: 10, y: 10, width: 400, height: 200)
        ok("a box in any direction, never over the edge", Marks.box(NSPoint(x: 210, y: 110), NSPoint(x: 110, y: 60), in: area) == CGRect(x: 0.25, y: 0.25, width: 0.25, height: 0.25) && Marks.box(NSPoint(x: 310, y: 160), NSPoint(x: 900, y: 900), in: area) == CGRect(x: 0.75, y: 0.75, width: 0.25, height: 0.25)); ok("a click or a slip is not a box", Marks.box(NSPoint(x: 50, y: 50), NSPoint(x: 55, y: 90), in: area) == nil)
        ok("the number stays inside the picture", [NSRect(x: 10, y: 10, width: 60, height: 40), NSRect(x: 380, y: 180, width: 30, height: 30), NSRect(x: 10, y: 10, width: 400, height: 200), NSRect(x: 100, y: 100, width: 50, height: 50)].allSatisfy { area.contains(Marks.label($0, NSSize(width: 22, height: 22), 1, in: area)) })
        let page = file(tmp, "page.png", picture(1200, 800), age: 0, from: now), before3 = try! Data(contentsOf: page), pic = Shot(url: page, date: now, bytes: before3.count, fromClipboard: true), other = Shot(url: trio[0], date: now.addingTimeInterval(-400), bytes: small.count, fromClipboard: true)
        s.show([pic, other], now: now); key(49); let pv = Preview(pic, strip: s, room: NSSize(width: 900, height: 700))!; s.preview = pv
        let pw = Panel(size: pv.frame.size, keyed: false); pw.contentView = pv; ok("the big picture never takes the keys from the strip", !pw.canBecomeKey)
        func drag(_ a: NSPoint, _ b: NSPoint) { for (t, p) in [(NSEvent.EventType.leftMouseDown, a), (.leftMouseDragged, b), (.leftMouseUp, b)] {
            let at = pv.convert(NSPoint(x: pv.picture.minX + p.x * pv.picture.width, y: pv.picture.minY + p.y * pv.picture.height), to: nil), e = NSEvent.mouseEvent(with: t, location: at, modifierFlags: [], timestamp: 0, windowNumber: pw.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
            t == .leftMouseDown ? pv.mouseDown(with: e) : t == .leftMouseDragged ? pv.mouseDragged(with: e) : pv.mouseUp(with: e) } }
        ok("without a box it only says how", pills(pv).isEmpty); drag(NSPoint(x: 0.25, y: 0.25), NSPoint(x: 0.5, y: 0.5)); drag(NSPoint(x: 0.9, y: 0.9), NSPoint(x: 0.7, y: 0.6)); drag(NSPoint(x: 0.1, y: 0.1), NSPoint(x: 0.1, y: 0.1))
        ok("dragging draws boxes, and picks the picture", s.boxes[page]?.count == 2 && s.picked == [pic] && pills(pv) == ["Add with 2 boxes ↩"] && cards(s)[0].boxes.count == 2)
        key(51); ok("⌫ takes the last box, not your pick", s.boxes[page]?.count == 1 && s.picked == [pic] && pills(pv) == ["Add with 1 box ↩"]); s.toggle(other); ok("more pictures picked: the button counts those", pills(s).contains("Add 2 ↩")); s.toggle(other)
        key(36); ok("Return adds it", host.log.last == "paste page"); let cache4 = tmp.appendingPathComponent("cache4"), sent = App.files([pic, other], s.boxes, for: .t3, cache: cache4)
        ok("a copy with the box goes in, the other one as it is", sent.map(\.lastPathComponent) == ["page (1 box).png", "1.png"] && Thumbs.pixels(sent[0]) == NSSize(width: 1200, height: 800)); ok("your screenshot itself did not change", (try! Data(contentsOf: page)) == before3)
        let seen = NSBitmapImageRep(data: try! Data(contentsOf: sent[0]))!, clean = NSBitmapImageRep(data: before3)!
        func red(_ r: NSBitmapImageRep, _ x: Int, _ y: Int) -> Bool { r.colorAt(x: x, y: y).map { $0.redComponent > 0.85 && $0.greenComponent < 0.45 && $0.blueComponent < 0.45 } ?? false }
        ok("the box is where you drew it", red(seen, 450, 200) && red(seen, 300, 300) && red(seen, 600, 300) && !red(seen, 450, 300) && !red(clean, 450, 200) && red(seen, 303, 180))
        let huge = file(tmp, "huge.png", picture(2100, 2100, noise: true), age: 0, from: now), hs = Shot(url: huge, date: now, bytes: try! huge.resourceValues(forKeys: [.fileSizeKey]).fileSize!, fromClipboard: false), hb = App.files([hs], [huge: [CGRect(x: 0.2, y: 0.2, width: 0.3, height: 0.3)]], for: .t3, cache: cache4)
        ok("a big one with a box still fits T3", (try! hb[0].resourceValues(forKeys: [.fileSizeKey]).fileSize!) <= Limits.image && hb[0] != huge)
        key(51); key(51); ok("no box left: ⌫ in the big picture still keeps your pick", s.picked == [pic] && s.boxes[page] == [] && App.files([pic], s.boxes, for: .t3, cache: cache4) == [page]); key(53); key(51); ok("outside it ⌫ starts over", s.picked.isEmpty && s.boxes.isEmpty)
        s.show(shots, now: now); s.clear()

        // Shapes
        ok("tall, wide and normal keep their shape", Card.shape(NSSize(width: 390, height: 780)) == NSSize(width: 36, height: 72) && Card.shape(NSSize(width: 2000, height: 200)) == NSSize(width: 209, height: 21) && Card.shape(NSSize(width: 1600, height: 1000)) == NSSize(width: 115, height: 72))
        ok("a very thin one stays big enough to click", Card.shape(NSSize(width: 60, height: 2000)).width == 34)

        // T3's message box: numbers read from the real app on 30 Dec 2026
        let up = [CGRect(x: 120, y: 1274, width: 1012, height: 67), CGRect(x: 120, y: 1274, width: 1012, height: 67), CGRect(x: 97, y: 1251, width: 1058, height: 102), CGRect(x: 96, y: 1250, width: 1060, height: 162), CGRect(x: 96, y: 1250, width: 1060, height: 162), CGRect(x: 96, y: 1201, width: 1060, height: 211), CGRect(x: 96, y: 1201, width: 1060, height: 239), CGRect(x: 0, y: 1189, width: 1252, height: 251), CGRect(x: 0, y: 75, width: 1252, height: 1365)]
        let box = ChatBox.around(CGRect(x: 115, y: 1269, width: 1023, height: 78), up)
        ok("finds the message box itself, not the drawer on top", box.map { $0.minX == 96 && $0.minY == 1250 && $0.width == 1060 } ?? false)
        ok("the strip sits on it, 22 px in on both sides", App.dock(NSRect(x: 96, y: 28, width: 1060, height: 162)) == NSRect(x: 118, y: 189, width: 1016, height: Strip.height))

        let cl = "com.anthropic.claudefordesktop"
        ok("each chat app has its own name for the box, and an app without one keeps the loose strip", ChatBox.known(["tiptap", "ProseMirror"], cl) && !ChatBox.known(["composer-editor"], cl) && !ChatBox.known(["ProseMirror"]) && !ChatBox.known(["composer-editor", "ProseMirror"], "com.openai.codex") && !ChatBox.known(["ProseMirror"], "com.apple.Safari"))
        ok("a message box with another name still counts, a terminal does not", ChatBox.known(["composer-editor"]) && !ChatBox.known(["prompt"]) && ChatBox.stands(in: "AXTextArea", ["prompt"], CGSize(width: 1000, height: 60)) && !ChatBox.stands(in: "AXTextArea", ["xterm-helper-textarea"], CGSize(width: 1000, height: 60)) && !ChatBox.stands(in: "AXTextField", [], CGSize(width: 1000, height: 60)) && !ChatBox.stands(in: "AXTextArea", [], CGSize(width: 120, height: 20)))
        func w2(_ p: Int, _ x: Double, _ wide: Double, _ high: Double, layer: Int = 0) -> [String: Any] { [kCGWindowOwnerPID as String: pid_t(p), kCGWindowLayer as String: layer, kCGWindowBounds as String: CGRect(x: x, y: 0, width: wide, height: high).dictionaryRepresentation] }
        ok("two windows: the one in front, not the biggest", App.front([w2(9, 1, 900, 900), w2(5, 2, 2000, 28), w2(5, 3, 800, 600), w2(5, 4, 2560, 1440)], 5)?.minX == 3 && App.front([w2(9, 1, 900, 900)], 5) == nil)

        // The preview stays on the screen
        let desk1 = NSRect(x: 0, y: 0, width: 2560, height: 1440), left = App.beside(NSRect(x: 20, y: 190, width: 600, height: 150), NSSize(width: 1100, height: 700), in: desk1)
        ok("preview next to the left edge stays on the screen", left == NSPoint(x: 8, y: 354))
        let high = NSRect(x: 800, y: 1230, width: 700, height: 150), roomy = App.room(high, in: desk1), low = App.beside(high, NSSize(width: 900, height: 600), in: desk1)
        ok("strip at the top of the screen: preview below it, and big enough", roomy.height > 1000 && low.y == 616); ok("normally above it", App.room(NSRect(x: 800, y: 190, width: 700, height: 150), in: desk1).height == 1062)

        // Shortcuts
        func ev(_ c: UInt16, _ f: NSEvent.ModifierFlags) -> NSEvent { NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: f, timestamp: 0, windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: c)! }
        ok("⌥S and ⌥⇧S read right", Combo.open.label == "⌥S" && Combo.newest.label == "⌥⇧S"); ok("a bare letter is refused, a function key is fine", Combo(ev(1, [])) == nil && Combo(ev(1, .shift)) == nil && Combo(ev(96, []))?.label == "F5")
        Shortcut.open.save(Combo(key: 5, mods: 256), defs); ok("a changed shortcut is remembered", Shortcut.open.combo(defs).label == "⌘G" && Shortcut.newest.combo(defs) == .newest); Shortcut.open.save(nil, defs); ok("and goes back to normal", Shortcut.open.combo(defs) == .open)
        // With Control and Command added: the real keys would be taken away for a moment from the Handful you are using
        let hk = HotKeys(); ok("macOS accepts keys like ⌥S and ⌥⇧X", [Combo.open, .newest, .shoot, .choose].enumerated().allSatisfy { n, c in hk.set(UInt32(n + 1), Combo(key: c.key, mods: c.mods | controlKey | cmdKey)) {} }); for i in 1...4 { hk.drop(UInt32(i)) }
        var asked: [Combo?] = [], paused = false; let kw = KeysWindow(changed: { asked.append($1); return true }, pause: { paused = $0 })
        func button(_ v: NSView, _ t: Int) -> NSButton? { (v as? NSButton).flatMap { $0.tag == t ? $0 : nil } ?? v.subviews.lazy.compactMap { button($0, t) }.first }
        button(kw.contentView!, 1)?.performClick(nil); ok("recording lets go of the old keys first", paused); kw.take(ev(1, [])); ok("and waits for a good one", paused && asked.isEmpty); kw.take(ev(5, [.command, .option])); ok("then takes it", !paused && asked == [Combo(key: 5, mods: 256 | 2048)])

        // Which macOS, which advice
        func v(_ a: Int, _ b: Int) -> OperatingSystemVersion { OperatingSystemVersion(majorVersion: a, minorVersion: b, patchVersion: 0) }
        ok("macOS 15 and 26: Accessibility", [v(15, 4), v(26, 6)].allSatisfy { Access.era($0) == .classic } && Access.steps(.classic)[1].contains("Accessibility"))
        ok("macOS 27.0 to 27.2: Device Control and Data Access", [v(27, 0), v(27, 2)].allSatisfy { Access.era($0) == .device } && Access.steps(.device)[1].contains("Device Control and Data Access"))
        ok("macOS 27.3 and later: System & App Protection Override", [v(27, 3), v(27, 10), v(28, 0)].allSatisfy { Access.era($0) == .perApp } && Access.steps(.perApp)[0].contains("System & App Protection Override"))
        ok("the steps name the app they are for", Access.steps(.perApp, ChatApp.all[1]).joined().contains("Choose Claude") && !Access.steps(.perApp, ChatApp.all[1]).joined().contains("T3") && !Access.why(.perApp, ChatApp.all[1]).contains("T3") && Access.steps(.perApp).joined().contains("Choose T3 Code") && ChatApp.all.allSatisfy { Access.steps(.perApp, $0).joined().contains("Choose \($0.full),") })
        var yes = false; let gw = GuideWindow(bundle: App.t3, may: { yes }); ok("the guide starts with: not allowed", !gw.allowed); yes = true; gw.look(); ok("and sees the permission by itself", gw.allowed)
        func buttons(_ e: Access.Era) -> [String] { func all(_ v: NSView) -> [String] { ((v as? NSButton).map { [$0.title] } ?? []) + v.subviews.flatMap(all) }; return all(GuideWindow(bundle: App.t3, era: e, may: { false }).contentView!) }
        ok("from 27.3 the guide does not let macOS ask: that can end after a day", buttons(.perApp) == ["Open System Settings", "Later"] && buttons(.device) == ["Ask for Permission", "Open System Settings", "Later"])
        ok("a message stays long enough to read it", App.time("Copied. Press ⌘V to paste.", stay: false) == 3 && App.time("one two three four five six seven eight nine ten", stay: false) == 4.5 && App.time("Copied. Choose a chat, then press ⌘V.", stay: true) == 10)
        ok("one copied, more copied, and fewer than you picked", App.copied(1, of: 1) == "Copied. Press ⌘V to paste." && App.copied(3, of: 3) == "3 copied. Press ⌘V to paste them." && App.copied(1, of: 2) == "1 of 2 copied. Press ⌘V to paste.")
        ok("a long picture in parts, and too many for one message", App.copied(4, of: 1) == "4 copied. Press ⌘V to paste them. A long picture is in parts.")

        // Place on a full screen T3 (2560 x 1440) and near an edge
        let full = NSRect(x: 0, y: 0, width: 2560, height: 1440); let size = NSSize(width: 1060, height: Strip.height)
        ok("a small floating window sits in the middle", App.place(size, over: full) == NSPoint(x: 750, y: 170))
        ok("never leaves the screen", App.keep(NSPoint(x: 2400, y: -90), size: size, in: full) == NSPoint(x: 1492, y: 8))

        ok("your own clipboard was not touched", !((NSPasteboard.general.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []).contains { $0.path.contains(tmp.lastPathComponent) })
        try? fm.removeItem(at: tmp); defs.removePersistentDomain(forName: suite)
        print(bad == 0 ? "ALL PASS" : "\(bad) FAILED"); exit(bad == 0 ? 0 : 1)
    }

    /// Draws the states with sample pictures to PNGs in a folder, without showing anything on screen.
    static func render(to path: String) -> Never {
        _ = NSApplication.shared; setbuf(stdout, nil)      // so the last line is there when a check crashes
        let fm = FileManager.default; try! fm.createDirectory(at: tmp, withIntermediateDirectories: true); try! fm.createDirectory(atPath: path, withIntermediateDirectories: true)
        let now = Calendar.current.date(bySettingHour: 10, minute: 14, second: 0, of: Date())!
        let shots = [("a", 1.0, 1120, 600), ("b", 5, 390, 780), ("c", 5.5, 390, 780), ("d", 6, 390, 780), ("e", 50, 1600, 180), ("f", 90, 1280, 800), ("g", 100, 300, 1500), ("h", 800, 900, 900), ("i", 2000, 1400, 500), ("j", 3000, 800, 700)].enumerated().map { i, v -> Shot in
            Shot(url: file(tmp, v.0 + ".png", picture(v.2, v.3, hue: CGFloat(i) / 10, text: v.0.uppercased()), age: v.1 * 60, from: now), date: now.addingTimeInterval(-v.1 * 60), bytes: 1, fromClipboard: i != 4)
        }
        func save(_ v: NSView, _ name: String, dark: Bool) {
            let win = Panel(size: v.frame.size); win.appearance = NSAppearance(named: dark ? .darkAqua : .aqua); win.contentView = v; v.layoutSubtreeIfNeeded()
            let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!; v.cacheDisplay(in: v.bounds, to: rep); try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path).appendingPathComponent(name + ".png"))
        }
        let host = Host()
        func strip(_ w: CGFloat, docked: Bool = true) -> Strip { let s = Strip(width: w, host: host, loadNow: true); s.docked = docked; s.show(shots, now: now); return s }
        for dark in [false, true] {
            let d = dark ? "dark" : "light"
            save(strip(1016), "open-\(d)", dark: dark)
            let p = strip(1016); p.toggle(shots[3]); p.toggle(shots[2]); p.toggle(shots[7]); save(p, "picked-\(d)", dark: dark)
            let n = strip(480); n.toggle(shots[1]); save(n, "narrow-\(d)", dark: dark)
            host.pastes = false; let m = strip(692, docked: false); m.toggle(shots[0]); save(m, "mail-\(d)", dark: dark); host.pastes = true
            func none() -> Strip { let s = Strip(width: 692, host: host, loadNow: true); s.show([], now: now); return s }; save(none(), "empty-\(d)", dark: dark); host.readsFolder = false; save(none(), "blocked-\(d)", dark: dark); host.readsFolder = true
            let l = strip(1016); l.look(at: shots[0]); save(Preview(shots[0], strip: l, room: NSSize(width: 700, height: 420))!, "look-\(d)", dark: dark); save(Preview(shots[1], strip: l, room: NSSize(width: 700, height: 420))!, "look-kept-\(d)", dark: dark)
            l.mark(shots[0], CGRect(x: 0.2, y: 0.3, width: 0.25, height: 0.2)); l.mark(shots[0], CGRect(x: 0.6, y: 0.02, width: 0.3, height: 0.3)); save(Preview(shots[0], strip: l, room: NSSize(width: 700, height: 420))!, "boxes-\(d)", dark: dark); save(l, "boxes-strip-\(d)", dark: dark)
            for (n, e, ver) in [("26", Access.Era.classic, OperatingSystemVersion(majorVersion: 26, minorVersion: 6, patchVersion: 0)), ("272", .device, OperatingSystemVersion(majorVersion: 27, minorVersion: 2, patchVersion: 0)), ("273", .perApp, OperatingSystemVersion(majorVersion: 27, minorVersion: 3, patchVersion: 0))] {
                let g = GuideWindow(bundle: App.t3, era: e, version: ver, may: { dark }); g.appearance = NSAppearance(named: dark ? .darkAqua : .aqua); let v = g.contentView!; v.layoutSubtreeIfNeeded()
                let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!; v.cacheDisplay(in: v.bounds, to: rep); try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path).appendingPathComponent("guide\(n)-\(d).png"))
            }
            do { let g = GuideWindow(bundle: "com.anthropic.claudefordesktop", era: .perApp, version: OperatingSystemVersion(majorVersion: 27, minorVersion: 3, patchVersion: 0), may: { false }); g.appearance = NSAppearance(named: dark ? .darkAqua : .aqua); let v = g.contentView!; v.layoutSubtreeIfNeeded(); let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!; v.cacheDisplay(in: v.bounds, to: rep); try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path).appendingPathComponent("guide-claude-\(d).png")) }
            let k = KeysWindow(changed: { _, _ in true }, pause: { _ in }); k.appearance = NSAppearance(named: dark ? .darkAqua : .aqua); let v = k.contentView!; v.layoutSubtreeIfNeeded()
            let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!; v.cacheDisplay(in: v.bounds, to: rep); try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path).appendingPathComponent("keys-\(d).png"))
        }
        try? fm.removeItem(at: tmp); exit(0)
    }
}
