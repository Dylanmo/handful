import AppKit
import SwiftUI

/// The row with your AI apps: 1, 2, 3. Return takes the one you used last. Like the strip it takes the keys without making Handful the app in front.
final class Chooser: NSObject, ObservableObject, NSWindowDelegate {
    let list: [App.Pick], last: Int, picture: NSImage?, count: Int
    @Published private(set) var at: Int
    private var done: ((App.Pick?) -> Void)?, panel: KeyPanel?

    private final class KeyPanel: NSPanel {
        var keys: (NSEvent) -> Bool = { _ in false }
        override var canBecomeKey: Bool { true }
        override func keyDown(with e: NSEvent) { _ = keys(e) }
        override func performKeyEquivalent(with e: NSEvent) -> Bool { keys(e) || super.performKeyEquivalent(with: e) }
    }
    init(_ list: [App.Pick], last: Int, picture: URL?, count: Int, done: @escaping (App.Pick?) -> Void) {
        self.list = list; self.last = last; at = last; self.count = count; self.done = done; self.picture = picture.flatMap { Thumbs.load($0, side: Card.side) }
    }
    func show(over win: NSRect) {
        let v = NSHostingView(rootView: ChooserView(c: self)), z = v.fittingSize
        let p = KeyPanel(contentRect: NSRect(origin: .zero, size: z), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .statusBar; p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]; p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = true; p.hidesOnDeactivate = false; p.isReleasedWhenClosed = false; p.animationBehavior = .none
        p.contentView = v; p.keys = { [weak self] e in self?.key(e) ?? false }; p.delegate = self; panel = p
        let screen = (NSScreen.screens.first { $0.frame.contains(NSPoint(x: win.midX, y: win.midY)) } ?? NSScreen.main)?.frame ?? win
        p.setFrameOrigin(App.keep(App.place(z, over: win), size: z, in: screen)); p.makeKeyAndOrderFront(nil)
    }
    /// By place on the keyboard: on a French one 1, 2, 3 need Shift. The number pad works too.
    private static let digits: [[UInt16]] = [[18, 83], [19, 84], [20, 85], [21, 86], [23, 87]]
    func key(_ e: NSEvent) -> Bool {
        if e.modifierFlags.contains(.command) { if e.keyCode == 13 { cancel(); return true }; return false }
        if let n = Self.digits.firstIndex(where: { $0.contains(e.keyCode) }) { if list.indices.contains(n), !e.isARepeat { take(n) }; return true }
        switch e.keyCode {
        case 36, 76: if !e.isARepeat { take(at) }
        case 123, 124, 48: let back = e.keyCode == 123 || (e.keyCode == 48 && e.modifierFlags.contains(.shift)); at = (at + (back ? list.count - 1 : 1)) % list.count
        case 53: cancel()       // or Command W, or a click beside it: while you dictate another app may take Esc
        default: break
        }
        return true
    }
    func take(_ i: Int) { end(list[i]) }
    func cancel() { end(nil) }
    private func end(_ p: App.Pick?) { guard let d = done else { return }; done = nil; panel?.delegate = nil; panel?.orderOut(nil); panel = nil; d(p) }
    func windowDidResignKey(_ n: Notification) { cancel() }
}

struct ChooserView: View {
    @ObservedObject var c: Chooser
    @MainActor static func icon(_ p: App.Pick) -> NSImage { if case .app(let a) = p { return Icons.of(a) }; return Icons.browser }
    static func name(_ p: App.Pick) -> String { if case .app(let a) = p { return a.full }; return "This page" }
    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                Words("Where does it go?", 13, .semibold)
                if let i = c.picture { Image(nsImage: i).resizable().aspectRatio(contentMode: .fill).frame(width: 112, height: 70, alignment: .top).clipShape(.rect(cornerRadius: 8)).overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(Look.line)))
                    .overlay(alignment: .topTrailing) { if c.count > 1 { Text("\(c.count)").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white).padding(.horizontal, 6).frame(minWidth: 20, minHeight: 20).background(Color(Look.blue), in: .rect(cornerRadius: 6)).padding(5) } }.accessibilityHidden(true) }
            }
            HStack(spacing: 8) {
                ForEach(Array(c.list.enumerated()), id: \.offset) { i, p in
                    Button { c.take(i) } label: {
                        VStack(spacing: 5) {
                            Image(nsImage: Self.icon(p)).resizable().frame(width: 40, height: 40)
                            Words(Self.name(p), 13, .medium).lineLimit(1)
                            Text("\(i + 1)").font(.system(size: 12, weight: .semibold)).foregroundStyle(i == c.at ? Color.white : Color(Look.ink)).frame(width: 22, height: 20).background(Color(i == c.at ? Look.blue : Look.press), in: .rect(cornerRadius: 5))
                        }.frame(width: 92, height: 98).background(Color(i == c.at ? Look.tint : Look.group.withAlphaComponent(0)), in: .rect(cornerRadius: 11)).overlay(RoundedRectangle(cornerRadius: 11).stroke(Color(Look.blue), lineWidth: i == c.at ? 2 : 0)).contentShape(.rect)
                    }.buttonStyle(.plain).accessibilityLabel("\(Self.name(p)), \(i + 1)\(i == c.last ? ", used last" : "")")
                }
            }
        }.padding(14).background(Color(Look.card), in: .rect(cornerRadius: 16)).overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color(Look.line)))
    }
}
