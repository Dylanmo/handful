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
            d.front = t3; d.store.saveClipboard(png: picture(77, 60)); d.app.addNewest(); d.wait { !d.said.isEmpty || !d.box.got.isEmpty }; ok("NW-03: one that you copied a moment ago is there already, so it goes in", d.box.got.count == 1 && d.said.isEmpty); d.end()
            func w(_ p: Int, _ size: Double, _ alpha: Double = 1) -> [String: Any] { [kCGWindowOwnerPID as String: pid_t(p), kCGWindowLayer as String: 101, kCGWindowAlpha as String: alpha, kCGWindowBounds as String: CGRect(x: 0, y: 0, width: size, height: size).dictionaryRepresentation] }
            ok("NW-03: only something you can see of macOS's own screenshot tool counts", App.shown([w(4, 900), w(5, 160)], 5) && !App.shown([w(4, 900), w(5, 160, 0), w(5, 1)], 5) && !App.shown([], 5)) }

        do { let d = Desk("download"); d.may = [me, "T3"]; _ = file(d.store.savedFolder, "private.png", picture(70, 50), age: 5, from: Date())
            for f in [t3, nil] as [ChatApp?] { d.front = f; d.app.addNewest(); d.wait { !d.said.isEmpty || !d.box.got.isEmpty }; ok("ADD-04: a downloaded picture in the screenshot folder is not added, \(f == nil ? "from another app" : "in an AI app")", d.box.got.isEmpty && d.copied == 0 && d.said.first?.hasPrefix("No new screenshots.") == true); d.reset() }
            _ = saved(d, "real.png", 30); d.app.addNewest(); d.wait { !d.box.got.isEmpty }; ok("ADD-04: the real screenshot next to it is, and the strip shows both", d.box.got == [["real"]] && d.store.recent().count == 2); d.end() }

        try? fm.removeItem(at: tmp); return bad
    }
}
