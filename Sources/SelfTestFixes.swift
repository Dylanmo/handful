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

        try? fm.removeItem(at: tmp); return bad
    }
}
