import AppKit
import SwiftUI

/// The third part of the self-test: faults found by the test of 31 Dec 2026. Each check starts with the number of its case.
extension SelfTest {
    /// What macOS does with its own screenshots.
    static func mark(_ u: URL) { setxattr(u.path, "com.apple.metadata:kMDItemIsScreenCapture", "1", 1, 0, 0) }

    /// Gives back how many checks failed.
    static func fixes() -> Int {
        var bad = 0; func ok(_ n: String, _ c: Bool) { print((c ? "PASS " : "FAIL ") + n); if !c { bad += 1 } }
        let t3 = ChatApp.all[0], claude = ChatApp.all[1], fm = FileManager.default, me = Bundle.main.bundleIdentifier ?? ""      // me: this test plays the AI app in front
        func spin(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
        func saved(_ d: Desk, _ n: String, _ age: Double, _ p: Data = picture(72, 60)) -> Shot { let u = file(d.store.savedFolder, n, p, age: age, from: Date()); mark(u); return d.store.recent().first { $0.url.lastPathComponent == n }! }

        do { let d = Desk("again"), a = saved(d, "earlier.png", 60); d.store.markUsed([a], app: "T3"); d.front = t3
            d.app.addNewest(); d.wait { !d.said.isEmpty }; ok("NW-02, ADD-08: in an AI app, newest used already, no permission: not copied again, and it says so", d.copied == 0 && d.said == ["No new screenshots. Press ⌥S to pick an older one."]); d.reset()
            d.may = [me]; d.app.addNewest(); d.wait { !d.said.isEmpty || !d.box.got.isEmpty }; ok("NW-02: with permission the same: not added again", d.box.got.isEmpty && d.said.count == 1); d.reset()
            _ = saved(d, "later.png", 5); d.app.addNewest(); d.wait { !d.box.got.isEmpty }; ok("NW-02: a new one still goes in, only that one", d.box.got == [["later"]]); d.end() }

        do { let d = Desk("floats"); _ = saved(d, "previous.png", 90); d.app.floats = { true }; d.may = [me, "T3", "Claude"]
            for f in [t3, nil] as [ChatApp?] { d.front = f; d.app.addNewest(); d.wait { !d.said.isEmpty || !d.box.got.isEmpty }; ok("NW-03: new screenshot not saved yet, \(f == nil ? "from another app" : "in an AI app"): the one before it is not added, and it says so", d.box.got.isEmpty && d.copied == 0 && d.said.count == 1 && d.said[0].contains("not saved yet") && d.said[0].contains("⌥⇧S")); d.reset() }
            d.front = t3; d.store.saveClipboard(png: picture(77, 60)); d.app.addNewest(); d.wait { !d.said.isEmpty || !d.box.got.isEmpty }; ok("NW-03: one that you copied a moment ago is there already, so it goes in", d.box.got.count == 1 && d.said.isEmpty); d.reset()
            d.app.addNewest(); d.wait { !d.said.isEmpty || !d.box.got.isEmpty }; ok("NW-03: copied a moment ago but used already: the new one is still waited for", d.box.got.isEmpty && d.said.first?.contains("not saved yet") == true); d.end()
            func w(_ p: Int, _ size: Double, _ alpha: Double = 1) -> [String: Any] { [kCGWindowOwnerPID as String: pid_t(p), kCGWindowLayer as String: 101, kCGWindowAlpha as String: alpha, kCGWindowBounds as String: CGRect(x: 0, y: 0, width: size, height: size).dictionaryRepresentation] }
            ok("NW-03: only something you can see of macOS's own screenshot tool counts", App.shown([w(4, 900), w(5, 160)], 5) && !App.shown([w(4, 900), w(5, 160, 0), w(5, 1)], 5) && !App.shown([], 5)) }

        do { let d = Desk("download"); d.may = [me, "T3"]; _ = file(d.store.savedFolder, "private.png", picture(70, 50), age: 5, from: Date())
            for f in [t3, nil] as [ChatApp?] { d.front = f; d.app.addNewest(); d.wait { !d.said.isEmpty || !d.box.got.isEmpty }; ok("ADD-04: a downloaded picture in the screenshot folder is not added, \(f == nil ? "from another app" : "in an AI app")", d.box.got.isEmpty && d.copied == 0 && d.said == ["No new screenshots. Press ⌥S to pick the newest picture."]); d.reset() }
            _ = saved(d, "real.png", 30); d.app.addNewest(); d.wait { !d.box.got.isEmpty }; ok("ADD-04: the real screenshot next to it is, and the strip shows both", d.box.got == [["real"]] && d.store.recent().count == 2); d.end() }

        do { let h = Host(), pics = [1.0, 2, 3].map { Shot(url: tmp.appendingPathComponent("p\($0).png"), date: Date().addingTimeInterval(-60 * $0), bytes: 1, fromClipboard: true) }; h.readsFolder = false
            for w in [1016.0, 692, 420, 280] { let s = Strip(width: w, host: h); s.show(pics); let head = s.subviews.first { $0.frame.height == 42 }!, all = head.subviews.sorted { $0.frame.minX < $1.frame.minX }
                ok("OP-12: folder closed and copied pictures there: the strip of \(Int(w)) says so, and nothing overlaps", all.contains { ($0 as? Pill)?.accessibilityLabel() == "Allow in System Settings" } && (w < 400 || all.contains { $0 is KeyHint && abs($0.frame.width - KeyHint([.word("Can't read your screenshot folder.")]).frame.width) < 1 }) && zip(all, all.dropFirst()).allSatisfy { $0.frame.maxX <= $1.frame.minX } && all.first!.frame.minX >= 0 && all.last!.frame.maxX <= w)
                s.toggle(pics[0]); ok("OP-12: at \(Int(w)) the button for what you picked stays", head.subviews.contains { ($0 as? Pill)?.accessibilityLabel() == "Add 1 ↩" }) }
            h.readsFolder = true; let s = Strip(width: 692, host: h); s.show(pics); ok("OP-12: folder open: no warning", !s.subviews.flatMap(\.subviews).contains { ($0 as? Pill)?.accessibilityLabel() == "Allow in System Settings" })
            let d = Desk("shut"); d.store.saveClipboard(png: picture(76, 60)); d.store.markUsed(d.store.recent(), app: "T3"); try! fm.setAttributes([.posixPermissions: 0], ofItemAtPath: d.store.savedFolder.path); d.app.addNewest(); d.wait { !d.said.isEmpty }; try! fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: d.store.savedFolder.path)
            ok("OP-12: ⌥⇧S does not say that there is nothing new when it can't look", d.said.count == 1 && d.said[0].hasPrefix("Handful can't read your screenshot folder.")); d.end() }

        do { func red(_ w: Int, _ h: Int) -> (Int, Int) { let u = file(tmp, "long\(h).png", picture(w, h), age: 0, from: Date()), c = Marks.copy(Shot(url: u, date: Date(), bytes: 1, fromClipboard: true), [CGRect(x: 0.2, y: 0.5, width: 0.4, height: 0.01)], to: tmp.appendingPathComponent("long"))!, r = NSBitmapImageRep(data: try! Data(contentsOf: c.url))!; var top = h, low = 0
                for y in stride(from: h * 2 / 5, to: h * 3 / 5, by: 3) { for x in stride(from: 0, to: w, by: 6) { if let p = r.colorAt(x: x, y: y), p.redComponent > 0.85, p.greenComponent < 0.45, p.blueComponent < 0.45 { top = min(top, y); low = max(low, y) } } }; return (top, low) }
            let (a, b) = red(600, 12000); ok("ADD-30: on a very long page the box and its number take \(b - a) pixels, not the page", b > a && b - a < 260); let (c, e) = red(1600, 1000); ok("ADD-30: on an ordinary one they are still there", e > c && e - c < 80) }

        do { let d = Desk("days"), s = Strip(width: 900, host: d.app)
            func look(_ w: Int, _ h: Int) -> (Preview, [NSTextField]) { let u = file(d.store.clipFolder, "look\(w).png", picture(w, h), age: 5, from: Date()), v = Preview(Shot(url: u, date: Date(), bytes: 1, fromClipboard: true), strip: s, room: NSSize(width: 1000, height: 900))!; return (v, v.subviews.flatMap(\.subviews).compactMap { $0 as? NSTextField }.sorted { $0.frame.minX < $1.frame.minX }) }
            for (n, t) in [(1, "1 day"), (7, "7 days")] { d.app.choices.days = n; ok("BX-09: \(t) chosen: the large picture says that", look(80, 60).1.first?.stringValue.hasSuffix("in the Trash after \(t)") == true) }
            for (w, h) in [(1179, 2556), (900, 9000), (40, 30), (1600, 1000)] { let (v, l) = look(w, h); ok("BX-10: \(w) x \(h): both texts have room, and the picture has its own shape", l.count == 2 && l[1].frame.minX - l[0].frame.maxX >= 29 && l[1].frame.maxX <= v.frame.width - 20 && abs(v.picture.width - v.picture.height * CGFloat(w) / CGFloat(h)) <= 1 && abs(v.picture.midX - v.frame.width / 2) <= 1) }; d.end() }

        do { let d = Desk("still-new", here: [t3], open: [t3]), a = saved(d, "a.png", 5); d.box.comes = false; d.app.addNewest(); d.wait { !d.said.isEmpty }
            ok("NEW-01: no permission, and T3 Code does not come: copied, but still new", d.said == [App.away("T3 Code")] && d.copied == 1 && d.store.usedIn(a) == nil); d.reset(); d.box.comes = true
            d.app.addNewest(); d.wait { !d.said.isEmpty }; ok("NEW-01: the next ⌥⇧S takes it again, and then it is used", d.said.first?.hasPrefix("Copied.") == true && d.store.usedIn(a) == "T3"); d.reset()
            let b = saved(d, "b.png", 1); d.may = ["T3"]; d.box.takes = false; d.app.addNewest(); d.wait { !d.said.isEmpty }; ok("AD-15: the app's Paste does not answer: it says so, it stays copied, and it is still new", d.said == [App.refused("T3 Code")] && d.copied == 1 && d.store.usedIn(b) == nil); d.end() }

        do { let d = Desk("drawn", here: [t3, claude]); func draw(_ s: Shot) { let p = Panel(size: NSSize(width: 900, height: Strip.height)), v = Strip(width: 900, host: d.app); v.show(d.store.recent()); v.mark(s, CGRect(x: 0.2, y: 0.2, width: 0.4, height: 0.4)); d.app.panel = p; d.app.strip = v }
            func onBoard() -> String { (d.board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL])?.first?.lastPathComponent ?? "nothing" }
            d.may = [me, "T3", "Claude"]; for (i, f) in ([t3, nil] as [ChatApp?]).enumerated() { let a = saved(d, "in\(i).png", 9 - Double(i)); d.front = f; draw(a); d.app.addNewest(); d.wait { !d.box.got.isEmpty }; ok("NEW-03: ⌥⇧S with the strip open, \(f == nil ? "from another app" : "in an AI app"): the box goes along", d.box.got == [["in\(i) (1 box)"]] && d.app.strip == nil); spin(1.7); d.reset() }
            d.may = []; for (i, f) in ([t3, nil] as [ChatApp?]).enumerated() { let a = saved(d, "copy\(i).png", 5 - Double(i)); d.front = f; draw(a); d.app.addNewest(); d.wait { !d.said.isEmpty }; ok("NEW-03: copied instead, \(f == nil ? "from another app" : "in an AI app"): the same", onBoard() == "copy\(i) (1 box).png"); d.reset() }
            d.open = [:]; let a = saved(d, "shut.png", 1); draw(a); d.app.addNewest(); d.wait { !d.said.isEmpty }; ok("NEW-03: no app open: the same", onBoard() == "shut (1 box).png"); d.end() }

        do { let d = Desk("redrawn", here: [t3]), a = saved(d, "a.png", 5); d.may = [me, "T3"]; d.front = t3; d.store.markUsed([a], app: "T3")
            let p = Panel(size: NSSize(width: 900, height: Strip.height)), v = Strip(width: 900, host: d.app); v.show([a]); v.mark(a, CGRect(x: 0.2, y: 0.2, width: 0.4, height: 0.4)); d.app.panel = p; d.app.strip = v
            d.app.floats = { true }; d.app.addNewest(); d.wait { !d.said.isEmpty }; ok("NEW-03: ⌥⇧S refused while a screenshot is pending: the list stays open with your box", d.app.strip === v && d.box.got.isEmpty); d.reset()
            d.app.floats = { false }; d.app.addNewest(); d.wait { !d.box.got.isEmpty }; ok("NEW-03: a box on a used screenshot makes it go in again, with the box", d.box.got == [["a (1 box)"]]); d.end() }

        do { let d = Desk("lying"), a = saved(d, "a.png", 5), v = Strip(width: 900, host: d.app); v.show([a]); v.mark(a, CGRect(x: 0.2, y: 0.2, width: 0.4, height: 0.4)); d.app.panel = Panel(size: v.frame.size); d.app.strip = v; d.app.copy([a]); d.wait { !d.said.isEmpty }
            let u = (d.board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL])?.first, two = Date().addingTimeInterval(7200); d.app.tidy(now: two); ok("CB-16: two hours later the copy with your box is still on the clipboard, and still there", u?.lastPathComponent == "a (1 box).png" && fm.fileExists(atPath: u!.path))
            d.board.clearContents(); d.board.setString("other", forType: .string); d.app.tidy(now: two); ok("CB-16: you copied something else: then it goes", !fm.fileExists(atPath: u!.path)); d.end() }

        do { let d = Desk("quit"); d.board.setString("my text", forType: .string); _ = d.app.loan.take([tmp.appendingPathComponent("x.png")]); d.app.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification)); ok("MB-05: Quit right after adding: your own clipboard is back", d.board.string(forType: .string) == "my text")
            _ = d.app.loan.take([tmp.appendingPathComponent("x.png")]); d.app.loan.leave(); d.app.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification)); ok("MB-05: files that you still have to paste stay", d.copied == 1); d.end() }

        do { let d = Desk("off"), p = picture(75, 60), a = saved(d, "a.png", 5, p); try! fm.createDirectory(at: d.app.sent, withIntermediateDirectories: true); _ = file(d.app.sent, "t.png", p, age: 1, from: Date()); func look() { var ready = false; d.app.findPasted { ready = true }; d.wait { ready } }
            d.app.choices.turn(t3, on: false); look(); ok("AD-28: T3 Code turned off: its pictures are left alone", d.store.usedIn(a) == nil); d.app.choices.turn(t3, on: true); look(); ok("AD-28: turned on again: it counts what you pasted yourself", d.store.usedIn(a) == "T3"); d.end() }

        do { let b = NSPasteboard(name: .init("handful.passing.\(getpid())")), l = Loan(b), mark = NSPasteboard.PasteboardType("org.nspasteboard.TransientType"), files = (1...3).map { file(tmp, "pass\($0).png", picture(60, 40), age: 0, from: Date()) }; func has() -> Bool { b.types?.contains(mark) ?? false }
            func names() -> [String] { (b.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []).map(\.lastPathComponent) }
            b.clearContents(); b.setString("mine", forType: .string); let t = l.take(files); ok("ADD-25: what is lent for a moment is marked as passing by, and the three files still paste in order", has() && names() == files.map(\.lastPathComponent) && b.pasteboardItems?.count == 3)
            ok("ADD-25: your own text comes back whole, marked too", l.giveBack(t) && has() && b.string(forType: .string) == "mine" && b.pasteboardItems?.count == 1); let again = l.take(files); ok("ADD-25: a second time too", l.giveBack(again) && has() && b.string(forType: .string) == "mine")
            b.clearContents(); let none = l.take(files); ok("ADD-25: an empty clipboard comes back empty", l.giveBack(none) && (b.types ?? []).isEmpty); Paster.write(files, to: b); ok("ADD-25: copied to stay: no mark, so a clipboard manager keeps it", !has()); b.releaseGlobally() }

        do { let d = Desk("cleaned"), base = d.store.clipFolder.deletingLastPathComponent(); try! fm.removeItem(at: base); ok("ADD-28: Handful's folder deleted while it runs: a copied picture is still saved", d.store.saveClipboard(png: picture(74, 60)) != nil && d.store.recent().count == 1)
            try? fm.removeItem(at: base); d.may = ["T3"]; d.app.shoot(); d.wait { !d.said.isEmpty || !d.box.got.isEmpty }; ok("ADD-28: and ⌥X works", d.box.got.count == 1 && !d.said.contains { $0.hasPrefix("Couldn't save") }); try? fm.removeItem(at: d.store.keptFolder); ok("ADD-28: and Keep", d.store.recent().first.map { d.store.keep($0) != nil } == true); d.end() }

        ok("ADD-14: the card says which keys there really are", (2...4).map(SettingsModel.press) == ["Press 1 or 2", "Press 1, 2 or 3", "Press 1 to 4"])

        do { let d = Desk("step1"), m = d.app.model; for e in [Access.Era.classic, .device] { m.era = e; m.thing = "all"; m.look(now: true); ok("PM-13: \(Access.page(e)): step 1 names the button under it", m.asks && m.windowSteps?.steps.first?.t == "Click “Ask for Permission” below" && m.windowSteps?.steps.count == 3 && m.windowSteps?.clip.say.contains("Ask for Permission") == true) }
            d.app.mayShoot = { false }; m.era = .perApp; m.thing = "shot"; m.look(now: true); ok("PM-13: Screenshots, before the first question: the same, on every macOS", m.asks && m.windowSteps?.steps.first?.t == "Click “Ask for Permission” below"); ok("PM-13: the card next to System Settings keeps its own step 1", m.steps?.steps.first?.t == "Click “Open System Settings”")
            d.prefs.set(true, forKey: "askedShoot"); ok("PM-13: after that the button opens the page, and step 1 says so", !m.asks && m.windowSteps?.steps.first?.t == "Click “Open System Settings”"); d.end() }

        do { let d = Desk("none", here: [], open: []), m = d.app.model; for e in [Access.Era.classic, .device, .perApp] { m.era = e; m.look(now: true); ok("No AI app on this Mac, \(Access.page(e)): only the permission for screenshots", m.things == ["shot"] && m.what == "shot") }
            d.here = [t3]; m.era = .classic; ok("With one: asked as before", m.things == ["all", "shot"]); d.app.choices.turn(t3, on: false); ok("That one turned off: not asked", m.things == ["shot"]); d.end() }

        do { let d = Desk("told"), m = d.app.model; ok("ADD-01: Settings, Apps says that copied pictures are saved, and where to turn it off", m.part == .apps && m.saving == "Handful also saves pictures you copy, for 2 days. To turn this off, go to Settings, Screenshots."); d.app.choices.days = 1; ok("ADD-01: with your own number of days", m.saving?.contains("for 1 day.") == true)
            let with = NSHostingView(rootView: SettingsRoot(m: m)).fittingSize.height; d.app.choices.saves = false; let without = NSHostingView(rootView: SettingsRoot(m: m)).fittingSize.height; ok("ADD-01: the line is in the window (\(Int(with)) high), and gone when saving is off", m.saving == nil && with - without > 15); d.end() }

        ok("“Press ⌘V” stays 10 seconds, whatever way it was copied", [App.copied(1, of: 1), App.copied(3, of: 3), App.copied(1, of: 2), App.closed("Claude"), App.noneOpen, App.refused("Claude"), App.noBox].allSatisfy { App.time($0, stay: false) == 10 } && App.time("Added to T3 Code.", stay: false) == 3)

        try? fm.removeItem(at: tmp); return bad
    }
}
