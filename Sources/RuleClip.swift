import AppKit
import SwiftUI

/// The moving picture on top of Settings, Apps: it plays the rule you chose, with your own apps and your own shortcut. The same player as the other clips, but made here, because it follows your choices.
struct RuleScene: Equatable {
    enum End: Equatable { case app(Int), stay, copied }       // the place in the list of apps
    let from: Int?          // nil: the browser
    let end: End, asks: Bool, said: String
    static let size = NSSize(width: 648, height: 184)

    /// In the browser first, because that is where the rule counts. Then in one or two of your AI apps.
    static func all(_ on: [ChatApp], rule: Choices.Rule, to: ChatApp?, web: Bool) -> [RuleScene] {
        let there = "You are in the browser."
        guard !on.isEmpty else { return [RuleScene(from: nil, end: .copied, asks: false, said: "No AI app is turned on. It is copied: press ⌘V where you want it.")] }
        let i = to.flatMap(on.firstIndex(of:)) ?? 0, asks = on.count > 1 && rule == .ask
        let first = web ? RuleScene(from: nil, end: .stay, asks: false, said: "\(there) It is copied: press ⌘V on the page.")
            : asks ? RuleScene(from: nil, end: .app(1), asks: true, said: "\(there) You press 2, and it goes to \(on[1].full).")
            : RuleScene(from: nil, end: .app(i), asks: false, said: "\(there) It goes to \(on[i].full)\(on.count < 2 ? "" : rule == .last ? ", the one you used last" : ", as you chose").")
        return [first] + on.prefix(2).indices.map { RuleScene(from: $0, end: .app($0), asks: false, said: "You are in \(on[$0].full). It goes into the open chat.") }
    }

    func clip(_ on: [ChatApp], _ base: ClipBook) -> (ClipBook, ClipBook.Clip) {
        typealias N = ClipBook.Node; typealias S = ClipBook.Stop
        let late = asks ? 0.95 : 0, art = from == nil ? "price" : "chart", ratio = base.art[art].map { $0.w / $0.h } ?? 1.7
        var n: [N] = []
        // Where you are
        let pic = NSSize(width: 86 * ratio, height: 86), px = 24 + (236 - pic.width) / 2
        n.append(N(t: "r", x: 24, y: 16, w: 236, h: 130, r: 10, f: "grp", b: "line", sh: 1, n: [
            N(t: from == nil ? "app" : "app", x: 9, y: 6, w: 18, h: 18, i: from.map { $0 + 1 } ?? 9), N(t: "x", x: 33, y: 5, w: 180, h: 20, z: 13, wt: 600, f: "ink", text: from.map { on[$0].full } ?? "Browser"),
            N(t: "r", x: 0, y: 30, w: 236, h: 1, f: "line"), N(t: "v", x: px - 24, y: 38, w: pic.width, h: pic.height, r: 4, k: art)]))
        // Where it goes
        let names = on.isEmpty || end == .stay ? ["Copied"] : on.map(\.full), high: CGFloat = 34, top = 81 - CGFloat(names.count) * high / 2, hit: Int = { if case .app(let i) = end { return i }; return 0 }()
        for (i, name) in names.enumerated() {
            let y = top + CGFloat(i) * high, w = 46 + ceil(NSAttributedString(string: name, attributes: [.font: NSFont.systemFont(ofSize: 13, weight: .semibold)]).size().width) + (asks ? 28 : 0), mine = i == hit
            if mine { n.append(N(t: "r", x: 424, y: y, w: w, h: high - 4, r: 9, bw: 2, f: "grp", b: "blue", a: ["o": [S(0, 0), S(2.5 + late, 0), S(2.7 + late, 1, "out")]])) }
            n.append(N(t: "g", x: 424, y: y, w: w, h: high - 4, o: mine ? 1 : 0.45, n: [N(t: names == ["Copied"] ? "x" : "app", x: 6, y: 4, w: 22, h: 22, z: 15, wt: 600, f: "blue", text: names == ["Copied"] ? "✓" : nil, al: "c", i: i + 1), N(t: "x", x: 36, y: 5, w: w - 40, h: 20, z: 13, wt: 600, f: "ink", text: name)]
                + (asks ? [N(t: "r", x: w - 27, y: 5, w: 20, h: 20, r: 5, f: mine ? "blue" : "bar", n: [N(t: "x", x: 0, y: 0, w: 20, h: 20, z: 12, wt: 700, f: mine ? "white" : "ink", text: "\(i + 1)", al: "c")])] : [])))
        }
        // The screenshot on its way
        let x0 = 24 + (236 - 66) / 2.0, y0 = 66.0, x1 = 424 - 30.0, y1 = Double(top + CGFloat(hit) * high) - 4
        n.append(N(t: "r", x: x1, y: y1, w: 66, h: 40, r: 5, bw: 2, o: 0, s: 0.45, f: "grp", b: "blue", sh: 1, clip: 1, c: 1, n: [N(t: "v", x: 0, y: 0, w: 66, h: 66 / ratio, k: art)],
            a: ["o": [S(0, 0), S(1.3, 0), S(1.5, 1), S(2.45 + late, 1), S(2.65 + late, 0)], "x": [S(0, x0), S(1.9 + late, x0), S(2.6 + late, x1, "io")], "y": [S(0, y0), S(1.9 + late, y0), S(2.6 + late, y1, "io")], "s": [S(0, 1.25), S(1.3, 1.25), S(1.55, 1, "out"), S(1.9 + late, 1), S(2.6 + late, 0.45, "io")]]))
        n.append(N(t: "x", x: 0, y: 156, w: 648, h: 20, z: 13, wt: 600, f: "ink", text: said, al: "c", a: ["o": [S(0, 0), S(2.6 + late, 0), S(2.8 + late, 1)]]))
        n.append(N(t: "x", x: 0, y: 156, w: 648, h: 20, z: 13, wt: 600, o: 0, f: "ink", text: from.map { "You are in \(on[$0].full)" } ?? "You are in the browser", al: "c", a: ["o": [S(0, 1), S(2.45 + late, 1), S(2.6 + late, 0)]]))
        let keys = [ClipBook.Key(act: "shoot", at: [0.8])] + (asks ? [ClipBook.Key(k: ["2"], at: [2.1])] : [])
        return (ClipBook(w: Self.size.width, h: Self.size.height, colours: base.colours, art: base.art, clips: []), ClipBook.Clip(id: "rule", title: said, line: "", say: said, dur: 5.2 + late, stills: [1.7], coming: nil, keys: keys, n: n))
    }
}

/// Plays the scenes one after the other, once. A click shows the next one again.
final class RuleStage: NSView {
    private var id = "", made: [() -> ClipView] = [], next = 0, turns = 0
    private(set) var view: ClipView?
    override var intrinsicContentSize: NSSize { RuleScene.size }
    func set(_ scenes: [RuleScene], _ on: [ChatApp], shoot: String, move: Bool = true) {
        let new = "\(scenes)\(on.map(\.name))\(shoot)"; guard new != id, let base = Res.clips else { return }; id = new
        let icons = Dictionary(uniqueKeysWithValues: on.enumerated().map { ($0 + 1, Icons.of($1)) } + [(9, Icons.browser)])
        made = scenes.map { s in { let (b, c) = s.clip(on, base), v = ClipView(b, c, keys: ["shoot": shoot]); v.keySpot = CGPoint(x: 336, y: 81); v.icons = icons; return v } }
        next = 0; turns = 0; step(move)
    }
    private func step(_ move: Bool = true) {
        guard !made.isEmpty else { return }
        view?.done = {}; view?.stop(); view?.removeFromSuperview(); let v = made[next % made.count](); next += 1; view = v; addSubview(v)
        guard move else { return }
        v.done = { [weak self] in guard let self, self.window?.isVisible == true, self.turns < self.made.count - 1, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }; self.turns += 1; self.step() }
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { v.stop() } else { v.play() }
    }
    override func mouseDown(with e: NSEvent) { turns = made.count; step() }
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
}
