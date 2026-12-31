import AppKit
import SwiftUI

// MARK: Building blocks

extension Color { init(_ c: NSColor) { self.init(nsColor: c) } }
struct Words: View {
    let s: String, size: CGFloat, w: Font.Weight, c: NSColor
    init(_ s: String, _ size: CGFloat = 14, _ w: Font.Weight = .regular, _ c: NSColor = Look.ink) { self.s = s; self.size = size; self.w = w; self.c = c }
    var body: some View { Text(s).font(.system(size: size, weight: w)).foregroundStyle(Color(c)) }
}
private struct Head: View { let s: String; init(_ s: String) { self.s = s }; var body: some View { Words(s, 13, .semibold).padding(EdgeInsets(top: 18, leading: 4, bottom: 7, trailing: 4)).accessibilityAddTraits(.isHeader) } }
/// A line of help under a group, in the soft colour.
private struct Note: View { let s: String; init(_ s: String) { self.s = s }; var body: some View { Words(s, 13, .regular, Look.soft).fixedSize(horizontal: false, vertical: true).padding(EdgeInsets(top: 10, leading: 4, bottom: 0, trailing: 4)) } }
/// White card with thin lines between the rows.
private struct Box<C: View>: View {
    @ViewBuilder let c: C
    var body: some View {
        VStack(spacing: 0) { SwiftUI.Group(subviews: c) { all in ForEach(Array(all.enumerated()), id: \.offset) { i, v in if i > 0 { Color(Look.line).frame(height: 1) }; v } } }
            .background(Color(Look.group)).clipShape(.rect(cornerRadius: 11)).overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(Color(Look.line)))
    }
}
private struct Line<L: View, R: View>: View {
    let title: String, sub: String, off: Bool; @ViewBuilder let left: L; @ViewBuilder let right: R
    init(_ t: String, _ s: String = "", off: Bool = false, @ViewBuilder left: () -> L = { EmptyView() }, @ViewBuilder right: () -> R) { title = t; sub = s; self.off = off; self.left = left(); self.right = right() }
    var body: some View {
        HStack(spacing: 12) {
            left
            VStack(alignment: .leading, spacing: 1) { Words(title, 14, .medium, off ? Look.soft : Look.ink); if !sub.isEmpty { Words(sub, 13, .regular, Look.soft) } }.fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8); right
        }.padding(.horizontal, 12).padding(.vertical, 8).frame(minHeight: 50)
    }
}
private struct Pic: View { let i: NSImage, size: CGFloat; init(_ i: NSImage, _ size: CGFloat = 32) { self.i = i; self.size = size }; var body: some View { Image(nsImage: i).resizable().interpolation(.high).frame(width: size, height: size).accessibilityHidden(true) } }
private struct Switch: View {
    let name: String, on: Bool, set: (Bool) -> Void
    var body: some View { Toggle(name, isOn: Binding(get: { on }, set: set)).toggleStyle(.switch).labelsHidden().tint(Color(Look.blue)) }
}
/// Choices as pictures that you click.
private struct Card3<P: View>: View {
    let title: String, sub: String, on: Bool, tap: () -> Void; @ViewBuilder let pic: P
    var body: some View {
        Button(action: tap) {
            VStack(alignment: .leading, spacing: 1) {
                pic.frame(maxWidth: .infinity).frame(height: 96).background(Color(Look.stage)).clipShape(.rect(cornerRadius: 7)).padding(.bottom, 7)
                Words(title, 14, .medium); if !sub.isEmpty { Words(sub, 13, .regular, Look.soft) }
            }.padding(EdgeInsets(top: 8, leading: 8, bottom: 10, trailing: 8)).frame(maxWidth: .infinity, alignment: .leading).background(Color(Look.group)).clipShape(.rect(cornerRadius: 11))
                .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(Color(on ? Look.blue : Look.line), lineWidth: on ? 2.5 : 1)).contentShape(.rect)
        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
}
/// A view that AppKit draws: the clips.
private struct Kit<V: NSView>: NSViewRepresentable { let v: V; func makeNSView(context: Context) -> V { v }; func updateNSView(_ v: V, context: Context) {}; func sizeThatFits(_ p: ProposedViewSize, nsView: V, context: Context) -> CGSize? { nsView.intrinsicContentSize } }

struct SettingsRoot: View {
    @ObservedObject var m: SettingsModel
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch m.part { case .apps: AppsPart(m: m); case .permissions: PermissionsPart(m: m); case .shortcuts: ShortcutsPart(m: m); case .screenshots: ScreenshotsPart(m: m); case .general: GeneralPart(m: m); case .how: HowPart(m: m); case .about: AboutPart(m: m) }
        }.padding(16).frame(width: SettingsWindow.wide, alignment: .topLeading).fixedSize(horizontal: false, vertical: true).background(Color(Look.win))
    }
}

// MARK: Apps

struct AppsPart: View {
    @ObservedObject var m: SettingsModel
    private struct Stage: NSViewRepresentable {
        let scenes: [RuleScene], on: [ChatApp], shoot: String, move: Bool
        func makeNSView(context: Context) -> RuleStage { let v = RuleStage(frame: NSRect(origin: .zero, size: RuleScene.size)); v.set(scenes, on, shoot: shoot, move: move); return v }
        func updateNSView(_ v: RuleStage, context: Context) { v.set(scenes, on, shoot: shoot, move: move) }
        func sizeThatFits(_ p: ProposedViewSize, nsView: RuleStage, context: Context) -> CGSize? { RuleScene.size }
    }
    var body: some View {
        let on = m.on, rule = m.c.rule, shoot = m.key(.shoot)
        Stage(scenes: RuleScene.all(on, rule: rule, to: m.to, web: m.c.web), on: on, shoot: shoot, move: m.app.shows).clipShape(.rect(cornerRadius: 11)).accessibilityLabel("Where a screenshot goes")
        Head("AI apps you use")
        Box {
            ForEach(ChatApp.all, id: \.name) { a in
                let here = m.app.here(a) != nil, is_on = here && m.c.isOn(a), ok = m.ok(a.name)
                Line(a.full, !here ? "Not on this Mac" : !is_on ? "Off" : ok ? "Adds screenshots to the chat for you" : "Copies them, you press ⌘V", off: !is_on) { Pic(Icons.of(a)).opacity(here && !is_on ? 0.5 : 1) } right: {
                    if is_on, !ok { Button("Let Handful Add…") { m.thing = a.name; m.part = .permissions } }
                    Switch(name: a.full, on: is_on) { m.turn(a, $0) }.disabled(!here)
                }
            }
            Line("AI chats in the browser", m.c.web ? "\(shoot) there copies, and you stay on the page" : "\(shoot) there goes to your AI app") { Pic(Icons.browser) } right: { Switch(name: "AI chats in the browser", on: m.c.web) { v in m.set { m.c.web = v } } }
        }
        if let s = m.saving { Note(s) }
        if on.count > 1 {
            Head("From any other app, \(shoot) goes to")
            HStack(spacing: 10) {
                Card3(title: "Last used", sub: "Now: \(m.lastUsed?.full ?? "")", on: rule == .last) { m.choose(.last) } pic: { RulePicture(rule: .last) }
                Card3(title: "Always the same", sub: on.first { $0.name == m.c.home }?.full ?? "You choose which one", on: rule == .same) { m.choose(.same) } pic: { RulePicture(rule: .same) }
                Card3(title: "Ask each time", sub: SettingsModel.press(on.count), on: rule == .ask) { m.choose(.ask) } pic: { RulePicture(rule: .ask) }
            }
            if rule == .same {
                HStack(spacing: 10) { Words("Always to"); Picker("Always to", selection: Binding(get: { m.to?.name ?? "" }, set: { v in m.set { m.c.home = v } })) { ForEach(on, id: \.name) { Text($0.full).tag($0.name) } }.labelsHidden().fixedSize() }.padding(.top, 10).padding(.leading, 4)
            }
        } else { Note(on.first.map { "\(shoot) always goes to \($0.full). It is the only one that is turned on." } ?? "Without an AI app Handful copies your screenshot, and you press ⌘V.") }
    }
}

/// Small pictures for the three rules. Drawn on 180 x 92.
struct RulePicture: View {
    let rule: Choices.Rule
    var body: some View {
        Canvas { g, z in
            let k = min(z.width / 180, z.height / 92); g.translateBy(x: (z.width - 180 * k) / 2, y: (z.height - 92 * k) / 2); g.scaleBy(x: k, y: k)
            let blue = Color(Look.blue), grey = Color(nsColor: NSColor(srgbRed: 0.545, green: 0.545, blue: 0.584, alpha: 0.35))
            func box(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ c: Color, _ r: Double) { g.fill(Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: r), with: .color(c)) }
            func shot(_ y: Double) {
                let r = CGRect(x: 18, y: y, width: 26, height: 18); box(18, y, 26, 18, .white, 3); g.fill(Path(ellipseIn: CGRect(x: 23.5, y: y + 4.5, width: 5, height: 5)), with: .color(Color(red: 0.94, green: 0.54, blue: 0.21)))
                var p = Path(); p.move(to: CGPoint(x: 21, y: y + 15)); for (a, b) in [(28.0, 10.0), (33, 13), (37, 9), (42, 15)] { p.addLine(to: CGPoint(x: a, y: y + b)) }; g.fill(p, with: .color(Color(red: 0.3, green: 0.56, blue: 0.69)))
                g.stroke(Path(roundedRect: r, cornerRadius: 3), with: .color(blue), lineWidth: 1.5)
            }
            func dash(_ p: Path) { g.stroke(p, with: .color(blue), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [4, 4])) }
            func line(_ a: CGPoint, _ b: CGPoint, bend: Bool = false) { var p = Path(); p.move(to: a); if bend { p.addCurve(to: b, control1: CGPoint(x: 90, y: a.y), control2: CGPoint(x: 90, y: b.y)) } else { p.addLine(to: b) }; dash(p) }
            switch rule {
            case .last:
                shot(37); line(CGPoint(x: 52, y: 46), CGPoint(x: 114, y: 46)); box(126, 8, 24, 24, grey, 7); box(126, 60, 24, 24, grey, 7); box(126, 34, 24, 24, blue, 7)
                g.stroke(Path(ellipseIn: CGRect(x: 120, y: 28, width: 36, height: 36)), with: .color(blue), lineWidth: 2)
                var h = Path(); h.move(to: CGPoint(x: 138, y: 40)); h.addLine(to: CGPoint(x: 138, y: 46)); h.addLine(to: CGPoint(x: 142, y: 49)); g.stroke(h, with: .color(.white), style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
            case .same:
                shot(10); shot(37); shot(64); line(CGPoint(x: 52, y: 19), CGPoint(x: 116, y: 45), bend: true); line(CGPoint(x: 52, y: 46), CGPoint(x: 114, y: 46)); line(CGPoint(x: 52, y: 73), CGPoint(x: 116, y: 47), bend: true); box(126, 34, 24, 24, blue, 7)
                var h = Path(); for (i, q) in [(132.0, 47.0), (138, 41), (144, 47), (144, 52), (132, 52)].enumerated() { i == 0 ? h.move(to: CGPoint(x: q.0, y: q.1)) : h.addLine(to: CGPoint(x: q.0, y: q.1)) }; h.closeSubpath(); g.fill(h, with: .color(.white))
            case .ask:
                shot(37); line(CGPoint(x: 52, y: 46), CGPoint(x: 76, y: 46)); box(84, 27, 88, 38, Color(Look.group), 10); g.stroke(Path(roundedRect: CGRect(x: 84, y: 27, width: 88, height: 38), cornerRadius: 10), with: .color(Color(Look.line)))
                for i in 0..<3 { box(91 + Double(i) * 26, 34, 22, 24, i == 1 ? blue : Color(Look.press), 6); g.draw(Text("\(i + 1)").font(.system(size: 13, weight: .semibold)).foregroundStyle(i == 1 ? .white : Color(Look.ink)), at: CGPoint(x: 102 + Double(i) * 26, y: 46)) }
            }
        }.accessibilityHidden(true)
    }
}

// MARK: Permissions

/// The clip with its steps. Made again when you look at another permission.
private struct StepsView: View {
    @StateObject var p: StepPlayer; let done, move, below: Bool
    var body: some View {
        let clip = Kit(v: p.view).frame(width: 400, height: 250).clipShape(.rect(cornerRadius: 11)).contentShape(.rect).onTapGesture { p.all() }
        let list = VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(p.steps.enumerated()), id: \.offset) { i, s in
                Button { p.one(i) } label: {
                    HStack(alignment: .top, spacing: 9) {
                        Text("\(i + 1)").font(.system(size: 12, weight: .bold)).foregroundStyle(p.now == i ? .white : Color(Look.ink)).frame(width: 22, height: 22).background(Color(p.now == i ? Look.blue : Look.press), in: .circle)
                        VStack(alignment: .leading, spacing: 1) { Words(s.t); if let x = s.s { Words(x, 13, .regular, Look.soft) } }.multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).padding(.top, 2)
                        Spacer(minLength: 0)
                    }.padding(.horizontal, 8).padding(.vertical, below ? 3 : 6).background(Color(p.now == i ? Look.tint : Look.tint.withAlphaComponent(0)), in: .rect(cornerRadius: 9)).contentShape(.rect)
                }.buttonStyle(.plain).accessibilityHint("Shows this step")
            }
        }
        SwiftUI.Group {
            if below { VStack(alignment: .leading, spacing: 8) { clip; list } }
            else { HStack(alignment: .top, spacing: 12) { VStack(alignment: .leading, spacing: 4) { clip; Button("Play Again") { p.all() }.buttonStyle(.link).font(.system(size: 13, weight: .medium)).padding(.leading, 2) }; list.frame(maxWidth: .infinity) } }
        }.onAppear { if move, !done { p.all() } else if !move { p.show(p.steps.count - 1) } }.onDisappear { p.rest() }
    }
}
extension SettingsModel {
    fileprivate func title(_ t: String) -> String { t == "shot" ? "Let Handful take screenshots" : "Let Handful add to \(chat(t)?.full ?? "your chats")" }
    fileprivate var stepsKey: String { "\(what)\(kind)\(era)" }
    @MainActor fileprivate func player(_ b: StepBook) -> StepPlayer { StepPlayer(b, icons: [1: Icons.handful, 2: Icons.of(chat(what) ?? on.first ?? .t3)]) }
}
struct PermissionsPart: View {
    @ObservedObject var m: SettingsModel
    private var shotIcon: some View { Image(systemName: "camera.viewfinder").font(.system(size: 17, weight: .medium)).foregroundStyle(.white).frame(width: 30, height: 30).background(Color(Look.blue), in: .rect(cornerRadius: 7)).accessibilityHidden(true) }
    private func tile(_ t: String) -> some View {
        let ok = m.ok(t), mine = t == m.what
        return Button { m.thing = t } label: {
            HStack(spacing: 9) {
                if t == "shot" { shotIcon } else if let a = m.chat(t) { Pic(Icons.of(a), 30) } else { HStack(spacing: -10) { ForEach(m.on.prefix(3), id: \.name) { Pic(Icons.of($0), 24) } } }
                VStack(alignment: .leading, spacing: 1) { Words(t == "shot" ? "Screenshots" : t == "all" ? "Your AI apps" : m.chat(t)?.full ?? "", 14, .medium).lineLimit(1); Words(ok ? "✓ Allowed" : m.ended(t) ? "Not any more" : "Not yet", 13, .regular, ok ? Look.done : Look.soft) }
                Spacer(minLength: 0)
            }.padding(.horizontal, 10).frame(maxWidth: .infinity, minHeight: 54).background(Color(Look.group)).clipShape(.rect(cornerRadius: 11)).overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(Color(mine ? Look.blue : Look.line), lineWidth: mine ? 2.5 : 1)).contentShape(.rect)
        }.buttonStyle(.plain).accessibilityAddTraits(mine ? .isSelected : []).accessibilityLabel("\(m.title(t)), \(ok ? "allowed" : "not allowed")")
    }
    var body: some View {
        let t = m.what, ok = m.ok(t), all = m.things, wide = all.count > 4 ? 3 : all.count
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: max(2, wide)), spacing: 8) { ForEach(all, id: \.self) { tile($0) } }
        VStack(alignment: .leading, spacing: 2) { Words(m.title(t), 15, .semibold); Words("The steps for macOS \(m.versionText), which this Mac has", 13, .regular, Look.soft) }.padding(EdgeInsets(top: 16, leading: 4, bottom: 10, trailing: 4))
        if let b = m.windowSteps { StepsView(p: m.player(b), done: ok, move: m.app.shows, below: false).id("\(m.stepsKey)\(m.asks)") }
        HStack(spacing: 12) {
            let b = Button(m.asks ? "Ask for Permission" : "Open System Settings") { m.openPage() }.controlSize(.large)
            if ok { b } else { b.buttonStyle(.borderedProminent).tint(Color(Look.blue)) }
            Words(why(t, ok), 13, .regular, Look.soft).fixedSize(horizontal: false, vertical: true)
        }.padding(.top, 14)
        if !ok, t != "shot", m.perApp { Note(m.ended(t) ? "It was allowed before. “Allow Until Tomorrow” ends after a day. With these steps it stays on." : "Does macOS ask by itself? “Allow Until Tomorrow” lasts one day. With these steps it stays on.") }
    }
    private func why(_ t: String, _ ok: Bool) -> String {
        if ok { return "✓ Nothing to do. To undo this: open the page and \(m.perApp && t != "shot" ? "click ⓘ next to Handful." : "turn off Handful.")" }
        if t == "shot" { return "Only for \(m.key(.shoot)) and \(m.key(.choose)). Later macOS may ask again: click Allow." }
        return (m.perApp ? "For \(m.chat(t)?.full ?? "") only, not for your whole Mac." : "This macOS has one switch for all apps together.") + " Without this, Handful copies your screenshots and you press ⌘V."
    }
}
/// The same steps, small, next to System Settings.
struct CardView: View {
    @ObservedObject var m: SettingsModel; let close: () -> Void
    var body: some View {
        let t = m.what, ok = m.ok(t)
        VStack(alignment: .leading, spacing: 9) {
            Words(m.title(t), 14, .semibold).padding(.horizontal, 2)
            if let b = m.steps { StepsView(p: m.player(b), done: false, move: m.app.shows, below: true).id(m.stepsKey) }
            HStack { Words(ok ? "✓ Done. " + (t == "shot" ? "Press \(m.key(.shoot)) to take one." : "Go to \(m.chat(t)?.full ?? "a chat") and press \(m.key(.open)).") : "Not allowed yet.", 13, ok ? .semibold : .regular, ok ? Look.done : Look.soft); Spacer(); Button("Close", action: close) }.padding(.horizontal, 2)
        }.padding(12).frame(width: 424).background(Color(Look.win))
    }
}

// MARK: Shortcuts

struct ShortcutsPart: View {
    @ObservedObject var m: SettingsModel
    @State private var straight = false
    @State private var all = false
    private func key(_ s: Slot) -> some View {
        let rec = m.recording == s, now = s.combo(m.app.prefs)?.label
        return Button { m.record(s) } label: { Text(rec ? "Press keys…" : now ?? "Add Key").font(.system(size: rec || now == nil ? 13 : 15, weight: rec || now == nil ? .medium : .semibold)).kerning(rec || now == nil ? 0 : 1).foregroundStyle(rec ? .white : Color(Look.ink)).padding(.horizontal, 12).frame(minWidth: 78, minHeight: 30).background(Color(rec ? Look.blue : Look.press), in: .rect(cornerRadius: 7)).contentShape(.rect) }
            .buttonStyle(.plain).accessibilityLabel("\(s.title), \(now ?? "no key"). Click to change")
    }
    private func keys(_ l: [(String, String)], _ w: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 6) { ForEach(l, id: \.0) { k, t in HStack(alignment: .firstTextBaseline, spacing: 10) { Words(k, 13, .medium).frame(width: w, alignment: .leading); Words(t, 13, .regular, Look.soft).fixedSize(horizontal: false, vertical: true) } } }
    }
    var body: some View {
        let lost = m.losing
        Head("In every app").padding(.top, -16)
        Box { ForEach(Shortcut.allCases, id: \.rawValue) { s in Line(s.title, m.more(s)) { key(.main(s)) } } }
        if !lost.isEmpty {
            HStack(spacing: 12) {
                Words("On your \(m.keyboard()) keyboard, \(lost.map { "\($0.0.label) types \($0.1)" }.joined(separator: " and ")). While Handful is on, you can't type \(lost.count == 1 ? "that letter" : "those letters") with \(lost.count == 1 ? "it" : "them").", 13).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0); Button("Use ⌃⌥ Instead") { m.keepLetters() }
            }.padding(12).background(Color(Look.tint), in: .rect(cornerRadius: 11)).padding(.top, 10)
        }
        Note(m.note.isEmpty ? "Click a shortcut, then press the new keys." : m.note).accessibilityAddTraits(.updatesFrequently)
        if !m.on.isEmpty {
            DisclosureGroup(isExpanded: $straight) {
                Box { ForEach(m.on, id: \.name) { a in if let n = ChatApp.all.firstIndex(of: a) { Line(Slot.app(n).title, "Into the chat that is open there") { key(.app(n)) } } } }.padding(.top, 6)
            } label: { Words("Straight to one app", 13, .medium) }.padding(.top, 14).padding(.horizontal, 4)
        }
        Head("While your screenshots are open")
        Box { VStack(alignment: .leading, spacing: 12) {
            Row5(small: false)
            HStack(alignment: .top) { keys(Array(KeyList.few.prefix(3)), 56).frame(maxWidth: .infinity, alignment: .leading); keys(Array(KeyList.few.suffix(3)), 56).frame(maxWidth: .infinity, alignment: .leading) }
        }.padding(12) }
        DisclosureGroup(isExpanded: $all) {
            Box { VStack(alignment: .leading, spacing: 14) { keys(KeyList.strip, 160); Words("With the mouse", 13, .semibold); keys(KeyList.mouse, 160) }.padding(12).frame(maxWidth: .infinity, alignment: .leading) }.padding(.top, 6)
        } label: { Words("All keys and mouse actions", 13, .medium) }.padding(.top, 12).padding(.horizontal, 4)
        Button("Restore Defaults") { m.normal() }.padding(.top, 14)
    }
}
/// The strip in small, with drawn samples. With `small` the used ones step back.
private struct Row5: View {
    let small: Bool
    @Environment(\.colorScheme) private var look
    private static var kept: [String: NSImage] = [:]
    private static func art(_ n: String, _ dark: Bool) -> (NSImage, CGFloat)? {
        guard let b = Res.clips, let a = b.art[n] else { return nil }; let k = "\(n)\(dark)"
        if let i = kept[k] { return (i, a.w / a.h) }
        let svg = b.colours.reduce(a.svg) { $0.replacingOccurrences(of: "var(--\($1.key))", with: $1.value[dark ? 1 : 0]) }
        guard let i = NSImage(data: Data(svg.utf8)) else { return nil }; kept[k] = i; return (i, a.w / a.h)
    }
    var body: some View {
        HStack(spacing: 9) {
            ForEach(Array(["price", "chart", "inv", "cal"].enumerated()), id: \.offset) { i, n in
                if let (p, r) = Self.art(n, look == .dark) {
                    let used = small && i > 1, h: CGFloat = used ? 36 : 60
                    Image(nsImage: p).resizable().frame(width: h * r, height: h).clipShape(.rect(cornerRadius: 7)).overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color(Look.line))).opacity(used ? 0.5 : 1)
                        .overlay(alignment: .bottomLeading) { if !used { Text(["A", "S", "D", "F"][i]).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white).frame(width: 18, height: 18).background(Color(Look.badge), in: .rect(cornerRadius: 5)).padding(5) } }
                }
            }
        }.accessibilityHidden(true)
    }
}

// MARK: Screenshots

struct ScreenshotsPart: View {
    @ObservedObject var m: SettingsModel
    var body: some View {
        let pair = "\(m.key(.shoot)) and \(m.key(.choose))", folder = m.app.store.savedFolder
        Head("Where they come from").padding(.top, -16)
        Box {
            Line("Your Mac's screenshot folder", m.app.store.blocked ? "Handful can't read it. Allow it in System Settings, Files & Folders." : "\((folder.path as NSString).abbreviatingWithTildeInPath). Handful only looks. It never moves or deletes these.") {
                m.app.store.blocked ? Button("Open System Settings") { NSWorkspace.shared.open(Access.filesSettings) } : Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([folder]) }
            }
            Line("Also save pictures you copy", "Skips copies with text or a link, and what a password app marks as secret") { Switch(name: "Also save pictures you copy", on: m.c.saves) { v in m.set { m.c.saves = v } } }
        }
        Head(m.c.saves ? "Copied pictures, and screenshots from \(pair)" : "Screenshots from \(pair)")
        Box {
            Line("Keep them for", "Then they go to the Trash. Right-click one to keep it") {
                Picker("Keep them for", selection: Binding(get: { m.c.days }, set: { m.setDays($0) })) { ForEach(Choices.dayChoices, id: \.self) { Text("\($0) day\($0 == 1 ? "" : "s")").tag($0) } }.pickerStyle(.segmented).labelsHidden().fixedSize()
            }
            Line(m.own, m.said.isEmpty ? "On this Mac, in Handful's own folder" : m.said) {
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([m.app.store.clipFolder]) }
                Button("Move All to Trash") { m.empty() }.disabled(m.app.store.own().count == 0)
            }
        }
        Head("What you see")
        Box { VStack(alignment: .leading, spacing: 10) { Row5(small: true); Words("Screenshots you used get small and lose their letter. So A is always the newest one you have not used.", 13, .regular, Look.soft).fixedSize(horizontal: false, vertical: true) }.padding(12).frame(maxWidth: .infinity, alignment: .leading) }
    }
}

// MARK: General

struct GeneralPart: View {
    @ObservedObject var m: SettingsModel
    private func half(_ dark: Bool) -> some View {
        let back = dark ? Color(white: 0.17) : Color(white: 0.9), card = dark ? Color(white: 0.07) : .white, field = dark ? Color(white: 0.25) : Color(white: 0.96)
        return VStack(spacing: 5) {
            HStack(spacing: 6) { ForEach([Color(red: 0.94, green: 0.54, blue: 0.21), Color(red: 0.3, green: 0.56, blue: 0.69)], id: \.self) { RoundedRectangle(cornerRadius: 4).fill($0).frame(width: 24, height: 22) }; Spacer(minLength: 0) }.padding(8).frame(maxWidth: .infinity).background(card, in: .rect(cornerRadius: 7)).clipped()
            RoundedRectangle(cornerRadius: 8).fill(field).frame(height: 18)
        }.padding(.horizontal, 12).frame(maxWidth: .infinity, maxHeight: .infinity).background(back)
    }
    var body: some View {
        Head("Appearance").padding(.top, -16)
        HStack(spacing: 10) {
            ForEach(Array(["Same as the Mac", "Light", "Dark"].enumerated()), id: \.offset) { i, t in
                Card3(title: t, sub: "", on: m.look == i) { m.set { m.app.setLook(i) } } pic: { HStack(spacing: 0) { if i != 2 { half(false) }; if i != 1 { half(true) } }.accessibilityHidden(true) }
            }
        }
        Head("Start")
        Box { Line("Open at login", "So no screenshot is missed") { Switch(name: "Open at login", on: m.login() == .enabled) { m.turnLogin($0) } } }
        if !m.said.isEmpty { Note(m.said) }
    }
}

// MARK: How it works

/// Six clips. They take turns once, the one under the mouse goes first, a click plays again.
private final class Clips: ObservableObject {
    let views: [ClipView]; private let tour: ClipTour
    init(_ keys: [String: String], _ icons: [Int: NSImage]) { views = Res.clips.map { b in b.clips.filter { $0.coming != 1 }.map { let v = ClipView(b, $0, keys: keys); v.icons = icons; return v } } ?? []; tour = ClipTour(views) }
    func begin() { tour.begin() }; func end() { tour.end() }; func only(_ v: ClipView) { tour.only(v) }
}
struct HowPart: View {
    @ObservedObject var m: SettingsModel
    @StateObject private var c: Clips
    init(m: SettingsModel) { self.m = m; _c = StateObject(wrappedValue: Clips(m.keys, Dictionary(uniqueKeysWithValues: m.on.prefix(3).enumerated().map { ($0 + 1, Icons.of($1)) }))) }
    var body: some View {
        LazyVGrid(columns: [GridItem(.fixed(318), spacing: 12), GridItem(.fixed(318))], spacing: 12) {
            ForEach(Array(c.views.enumerated()), id: \.offset) { _, v in
                VStack(alignment: .leading, spacing: 1) {
                    Kit(v: v).frame(width: 318, height: 172)
                    VStack(alignment: .leading, spacing: 1) { Words(v.clip.title, 14, .medium); Words(v.clip.line, 13, .regular, Look.soft) }.padding(EdgeInsets(top: 8, leading: 11, bottom: 10, trailing: 11))
                }.frame(width: 318, alignment: .leading).background(Color(Look.group)).clipShape(.rect(cornerRadius: 11)).overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(Color(Look.line))).contentShape(.rect)
                    .onTapGesture { c.only(v) }.onHover { if $0 { c.only(v) } }
            }
        }.onAppear { if m.app.shows { c.begin() } }.onDisappear { c.end() }
        HStack { Note("All other keys are in Shortcuts."); Spacer(); Button("Show All Keys") { m.part = .shortcuts }.padding(.top, 8) }
    }
}

// MARK: About

struct AboutPart: View {
    @ObservedObject var m: SettingsModel
    @State private var up: Int?
    @State private var dealt = false
    @Environment(\.accessibilityReduceMotion) private var calm
    private static let cards = [("The idea", 1), ("It works", 2), ("Boxes", 3), ("Settings", 4)].map { t, n in (t, Res.url("making/make\(n).jpg").flatMap { NSImage(contentsOf: $0) }) }
    private func link(_ t: String, _ u: String) -> some View { Button(t) { if let u = URL(string: u) { NSWorkspace.shared.open(u) } }.controlSize(.large) }
    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                ForEach(Array(Self.cards.enumerated()), id: \.offset) { i, c in
                    let d = Double(i) - 1.5, mine = up == i
                    VStack(alignment: .leading, spacing: 0) {
                        if let p = c.1 { Image(nsImage: p).resizable().aspectRatio(contentMode: .fill).frame(width: 186, height: 124).clipShape(.rect(cornerRadius: 5)) }
                        Words(c.0, 13).padding(EdgeInsets(top: 6, leading: 2, bottom: 7, trailing: 2))
                    }.padding(EdgeInsets(top: 7, leading: 7, bottom: 0, trailing: 7)).background(Color(Look.group), in: .rect(cornerRadius: 10)).overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color(Look.line))).shadow(color: .black.opacity(0.18), radius: 9, y: 6)
                        .scaleEffect(mine ? 1.12 : 1).rotationEffect(.degrees(mine ? 0 : d * 8)).offset(x: dealt || calm ? d * 118 : 0, y: (mine ? -14 : d * d * 7) + (dealt || calm ? 0 : 60)).opacity(dealt || calm ? 1 : 0).zIndex(mine ? 5 : Double(i))
                        .onTapGesture { move { up = mine ? nil : i } }.onHover { h in move { up = h ? i : up == i ? nil : up } }.accessibilityElement().accessibilityLabel("Picture from making Handful: \(c.0)")
                }
            }.frame(height: 226).frame(maxWidth: .infinity).onAppear { m.app.shows ? move { dealt = true } : (dealt = true) }
            Words("When something looks wrong in my app, I send AI a screenshot. I sent 353 in 12 days and lost too much time on it. So I made Handful, and Claude wrote the code.", 15).multilineTextAlignment(.center).lineSpacing(3).frame(width: 440).fixedSize(horizontal: false, vertical: true)
            Text("Dylan").font(.custom("Snell Roundhand", size: 34)).foregroundStyle(Color(Look.ink)).padding(.top, 6).padding(.bottom, 14)
            HStack(spacing: 8) { link("Tell Me What Is Missing", "https://github.com/dylanmo/handful/issues/new/choose"); link("See the Code", "https://github.com/dylanmo/handful") }
            Words("Version \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "test"). Free. Handful itself sends nothing. An independent app, with no connection to T3 Tools, Anthropic, OpenAI or Google.", 13, .regular, Look.soft).multilineTextAlignment(.center).frame(width: 480).fixedSize(horizontal: false, vertical: true).padding(.top, 14).padding(.bottom, 4)
        }.frame(maxWidth: .infinity)
    }
    private func move(_ f: @escaping () -> Void) { calm ? f() : withAnimation(.spring(duration: 0.32, bounce: 0.25), f) }
}
