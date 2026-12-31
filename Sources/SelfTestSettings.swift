import AppKit
import Carbon.HIToolbox
import ServiceManagement
import SwiftUI

/// The second half of the self-test: the rule for ⌥X, the row with 1, 2, 3, the permissions and the settings window.
extension SelfTest {
    /// One Handful with everything pretended: which apps are here, which are open, what macOS allows.
    final class Desk {
        let app: App, box: GoodBox, board: NSPasteboard, store: Store, prefs: UserDefaults, name: String
        var here: [ChatApp] = [], open: [ChatApp: NSRunningApplication] = [:], front: ChatApp?, web = false, may: Set<String> = [], said: [String] = [], launched: [String] = [], links: [String] = []
        /// Real processes that play the AI apps. Nothing is done to them: the box is a pretended one.
        static let actors = ["com.apple.finder", "com.apple.dock", "com.apple.systemuiserver", "com.apple.WindowManager"].compactMap { NSRunningApplication.runningApplications(withBundleIdentifier: $0).first }
        /// Shortcuts that only exist here, so the Handful you are using keeps its own. Like macOS it gives the same keys only once.
        final class Keys: HotKeys {
            var now: [UInt32: Combo] = [:], others: [Combo] = []
            override func set(_ id: UInt32, _ c: Combo, action: @escaping () -> Void) -> Bool { now[id] = nil; guard !others.contains(c), !now.values.contains(c) else { return false }; now[id] = c; return true }
            override func drop(_ id: UInt32) { now[id] = nil }
        }
        let keys = Keys()
        /// All of them stay until the test ends: a window may still draw itself when its part of the test is over.
        private static var all: [Desk] = []
        init(_ n: String, here: [ChatApp] = ChatApp.all, open: [ChatApp] = ChatApp.all) {
            name = "handful.desk.\(getpid()).\(n)"; prefs = UserDefaults(suiteName: name)!; board = NSPasteboard(name: .init(name)); board.clearContents(); box = GoodBox(board)
            let d = tmp.appendingPathComponent(n); store = Store(savedFolder: d.appendingPathComponent("saved"), base: d.appendingPathComponent("base"), defaults: prefs)
            try! FileManager.default.createDirectory(at: d.appendingPathComponent("saved"), withIntermediateDirectories: true)
            app = App(store: store, prefs: prefs, board: board, chat: box, cache: d.appendingPathComponent("cache"), sent: d.appendingPathComponent("sent"))
            Self.all.append(self); self.here = here; for (i, c) in ChatApp.all.enumerated() where open.contains(c) { self.open[c] = Self.actors[i % Self.actors.count] }
            app.shows = false; app.hot = keys; app.onSay = { [unowned self] in said.append($0) }; app.here = { [unowned self] c in self.here.contains(c) ? c.bundles[0] : nil }
            app.running = { [unowned self] b in ChatApp.of(b).flatMap { self.open[$0] } }; app.may = { [unowned self] b in b.map { x in may.contains(ChatApp.of(x)?.name ?? self.open.first { $0.value.bundleIdentifier == x }?.key.name ?? x) } ?? may.contains("all") }
            app.known = { [unowned self] a in a?.processIdentifier == getpid() ? front : self.open.first { $0.value.processIdentifier == a?.processIdentifier }?.key }; app.browser = { [unowned self] _ in web ? Browser.files : nil }
            app.inFront = { [unowned self] in box.raised > 0 && last != nil ? last : NSRunningApplication.current }; app.link = { [unowned self] in links.append($0.absoluteString); return true }; app.launch = { [unowned self] in launched.append($0) }
            app.mayShoot = { true }; app.floats = { false }; app.askShoot = { _ in }; box.front = { [unowned self] in last = $0 }
            app.capture = { [unowned self] to, done in size += 1; try! picture(size, 60).write(to: to); done() }
        }
        var last: NSRunningApplication?, size = 200
        func wait(_ c: () -> Bool) { let t = Date(); while !c(), Date().timeIntervalSince(t) < 5 { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) } }
        func reset() { said = []; launched = []; links = []; box.got = []; box.raised = 0; box.searched = 0; last = nil }
        var copied: Int { (board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL])?.count ?? 0 }
        func goal(_ from: ChatApp? = nil) -> String { front = from; defer { front = nil }; switch app.goal(from: .current) { case .chat(_, let c): return c.name; case .closed(let c): return "closed \(c.name)"; case .ask: return "ask"; case .stay: return "stay"; case .nowhere: return "nowhere" } }
        func key(_ c: UInt16, _ f: NSEvent.ModifierFlags = []) { wait { app.chooser != nil }; _ = app.chooser?.key(SelfTest.press(c, f)) }
        func end() { board.releaseGlobally(); prefs.removePersistentDomain(forName: name) }
    }
    static func press(_ c: UInt16, _ f: NSEvent.ModifierFlags = []) -> NSEvent { NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: f, timestamp: 0, windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: c)! }

    /// Gives back how many checks failed.
    static func settings() -> Int {
        var bad = 0; func ok(_ n: String, _ c: Bool) { print((c ? "PASS " : "FAIL ") + n); if !c { bad += 1 } }
        let t3 = ChatApp.all[0], claude = ChatApp.all[1], gpt = ChatApp.all[2], gemini = ChatApp.all[3], fm = FileManager.default

        // Where a screenshot goes
        let d = Desk("rule", here: [t3, claude, gpt]), c = d.app.choices
        ok("nothing chosen yet: every AI app on this Mac is on, and the last one used counts", d.app.apps() == [t3, claude, gpt] && c.rule == .last && !c.web && c.saves && c.days == 2 && d.goal() == "T3")
        c.remember(claude.bundles[0]); ok("the last one used, from any other app", d.goal() == "Claude"); c.remember(gpt.bundles[1]); ok("the older ChatGPT app counts as ChatGPT", d.goal() == "ChatGPT")
        ok("it is still known after a restart", App(store: d.store, prefs: d.prefs, board: d.board, chat: d.box).choices.used == [gpt.bundles[1], claude.bundles[0]])
        d.open[gpt] = nil; ok("closed meanwhile: the one before that", d.goal() == "Claude"); ok("in an AI app: into that one, whatever the rule says", ChatApp.all.prefix(3).allSatisfy { d.goal($0) == $0.name })
        c.rule = .same; ok("always the same, but none chosen: the last one used", d.goal() == "Claude"); c.home = "T3"; ok("always the same", d.goal() == "T3" && d.goal(claude) == "Claude"); d.open[t3] = nil; ok("that one is closed: it never goes to another app", d.goal() == "closed T3")
        c.turn(t3, on: false); ok("that one is turned off: the last one used again", d.goal() == "Claude" && d.goal(t3) == "Claude" && d.app.apps() == [claude, gpt]); c.turn(t3, on: true)
        c.rule = .ask; ok("ask each time, but not inside an AI app", d.goal() == "ask" && d.goal(gpt) == "ChatGPT"); d.web = true; ok("in the browser it goes to your AI app", d.goal() == "ask"); c.web = true; ok("unless you chat there: then you stay on the page", d.goal() == "stay"); d.web = false
        c.turn(t3, on: false); c.turn(gpt, on: false); ok("one app left: never a question", d.goal() == "Claude"); d.open = [:]; ok("and when it is closed it says so", d.goal() == "closed Claude"); c.turn(claude, on: false); ok("all turned off: nowhere", d.goal() == "nowhere" && d.app.apps().isEmpty)
        d.end()

        // The row with 1, 2, 3
        let e = Desk("row", here: [t3, claude, gpt], open: [t3, claude]); e.may = ["T3", "Claude"]; e.app.choices.remember(claude.bundles[0])
        e.app.shoot(choose: true); e.wait { e.app.chooser != nil }; ok("⌥⇧X with more apps: a row, always in the same order, on the one you used last", e.app.chooser?.list == [.app(t3), .app(claude), .app(gpt)] && e.app.chooser?.at == 1 && e.said.isEmpty && e.copied == 0)
        e.key(18); e.wait { !e.said.isEmpty }; ok("1 is T3: its search opens, you press ⌘V", e.box.searched == 1 && e.said == ["Copied. Choose a chat, then press ⌘V."] && e.copied == 1 && e.app.chooser == nil); e.reset()
        e.app.shoot(choose: true); e.key(36); e.wait { !e.said.isEmpty }; ok("Return is Claude: a new chat", e.links.first?.hasPrefix("claude://") == true && e.said == ["Copied. Press ⌘V in the new Claude chat."]); e.reset()
        e.app.link = { _ in false }; e.app.shoot(choose: true); e.key(124); e.key(76); e.wait { !e.said.isEmpty }; ok("an app that is not open: it opens", e.launched == [gpt.bundles[0]] && e.said == ["Copied. ChatGPT opens now. Go to a chat, then press ⌘V."]); e.reset()
        let before = e.store.recent().count; e.board.clearContents(); e.app.shoot(choose: true); e.key(23); ok("a number that is not there does nothing", e.app.chooser != nil); e.key(13, .command); e.wait { !e.said.isEmpty }
        ok("closed without choosing: kept with your screenshots, clipboard untouched", e.said == ["Not added. Press ⌥S to find it with your screenshots."] && e.store.recent().count == before + 1 && e.copied == 0); e.reset()
        e.app.choices.rule = .ask; e.app.shoot(); e.key(18); e.wait { !e.said.isEmpty }; ok("⌥X with “ask each time”: straight into the open chat, and it says which", e.box.got.count == 1 && e.box.searched == 0 && e.said == ["Added to T3 Code."]); e.reset()
        mark(file(e.store.savedFolder, "new.png", picture(990, 60), age: 0, from: Date().addingTimeInterval(1))); e.app.addNewest(); e.wait { e.app.chooser != nil || !e.said.isEmpty }; let row = e.app.chooser != nil; e.app.chooser?.cancel(); ok("⌥⇧S asks too, and cancelling says nothing: nothing was taken", row && e.said.isEmpty && e.app.chooser == nil); e.reset()
        e.board.clearContents(); e.app.shoot(); e.wait { e.app.chooser != nil }; let first = e.app.chooser; e.app.shoot(); e.wait { e.app.chooser != nil && e.app.chooser !== first }
        ok("pressed again while the row is open: the first one closes, the new one works", e.said == ["Not added. Press ⌥S to find it with your screenshots."] && e.app.chooser != nil); e.said = []; e.key(18); e.wait { !e.said.isEmpty }; ok("and takes your number", e.said == ["Added to T3 Code."] && e.app.chooser == nil); e.reset()
        e.app.choices.rule = .last; e.app.choices.web = true; e.web = true; e.app.shoot(); e.wait { !e.said.isEmpty }; ok("⌥X where you chat in the browser: copied, and no app comes to the front", e.said == ["Copied. Press ⌘V to paste."] && e.box.raised == 0 && e.copied == 1); e.reset()
        e.app.shoot(choose: true); e.wait { e.app.chooser != nil }; ok("the row there has your page too", e.app.chooser?.list.last == .browser); e.key(21); e.wait { !e.said.isEmpty }; ok("and that one copies", e.said == ["Copied. Press ⌘V to paste."] && e.box.raised == 0); e.reset(); e.web = false
        e.app.shoot(straight: t3); e.wait { !e.said.isEmpty }; ok("a key of its own always goes to that app", e.box.got.count == 1 && e.said == ["Added to T3 Code."]); e.reset()
        e.app.shoot(straight: gpt); e.wait { !e.said.isEmpty }; ok("and says when that app is closed", e.said == ["ChatGPT is not open. Open it, then press ⌘V."] && e.copied == 1); e.reset()
        e.here = [claude]; e.app.shoot(choose: true); e.wait { !e.said.isEmpty }; ok("one app: no row", e.app.chooser == nil && e.said.count == 1); e.reset(); e.app.shoot(); e.wait { !e.box.got.isEmpty }; RunLoop.main.run(until: Date().addingTimeInterval(0.1)); ok("and no message about where it went: there is only one", e.said.isEmpty); e.reset()
        e.here = [t3, claude]; e.open = [:]; e.app.shoot(); e.wait { !e.said.isEmpty }; ok("none is open: copied, and it says so", e.said == [App.noneOpen] && e.copied == 1); e.reset()

        // A permission that ends after a day
        e.open = [claude: Desk.actors[1]]; e.may = []; e.app.choices.had(Desk.actors[1].bundleIdentifier!); e.app.shoot(); e.wait { !e.said.isEmpty }
        ok("the permission is gone: it says that, once", e.said == ["Copied. Press ⌘V to paste. Handful may no longer add to Claude. See Settings, Permissions."]); e.reset(); e.app.shoot(); e.wait { !e.said.isEmpty }; ok("the next time only what to do", e.said == ["Copied. Press ⌘V to paste."]); e.end()

        // Copied pictures: saved or not, and for how long
        let s = Desk("saves"); let old = file(s.store.clipFolder, "old.png", picture(80, 50), age: 1.5 * 86400, from: Date()); s.app.choices.days = 7
        ok("7 days: nothing goes", s.store.tidy(remove: { try? fm.removeItem(at: $0) }) == 0); s.app.choices.days = 1; ok("1 day: that one goes", s.store.tidy(remove: { try? fm.removeItem(at: $0) }) == 1 && !fm.fileExists(atPath: old.path))
        let one = Shot(url: s.store.clipFolder.appendingPathComponent("x.png"), date: Date(), bytes: 1, fromClipboard: true); ok("the menu of a screenshot says the days you chose", s.app.menu(for: one).items[0].title == "Keep (Otherwise in the Trash After 1 Day)")
        _ = file(s.store.clipFolder, "a.png", picture(81, 50), age: 9, from: Date()); _ = file(s.store.clipFolder, "b.png", picture(82, 50), age: 9, from: Date()); let k = file(s.store.keptFolder, "k.png", picture(83, 50), age: 9, from: Date())
        ok("counts Handful's own pictures, not the kept ones", s.store.own().count == 2 && s.app.model.own.hasPrefix("2 pictures, ")); ok("one that can't be moved is counted", s.store.emptyOwn { _ in false } == 2)
        ok("all of them away, the kept one stays", s.store.emptyOwn { (try? fm.removeItem(at: $0)) != nil } == 0 && s.store.own().count == 0 && fm.fileExists(atPath: k.path) && s.app.model.own == "No pictures now")

        // Permissions, for three versions of macOS
        let m = s.app.model; s.here = [t3, claude, gpt]; m.era = .perApp; m.look(now: true)
        ok("from 27.3: one for each app, and one for screenshots", m.things == ["T3", "Claude", "ChatGPT", "shot"] && m.what == "T3" && m.kind == .first && m.steps?.steps.count == 5 && !m.asks)
        s.may = ["T3"]; m.look(now: true); ok("one is allowed: the next one, with the shorter steps", m.ok("T3") && m.what == "Claude" && m.kind == .more && m.steps?.steps.count == 4); s.app.choices.turn(t3, on: false); ok("also when that app is turned off here: macOS still has it", m.kind == .more && m.what == "Claude"); s.app.choices.turn(t3, on: true)
        m.thing = "T3"; ok("the one you clicked stays, also when it is allowed", m.what == "T3"); s.may = []; m.look(now: true); ok("allowed before, not any more", m.ended("T3") && !m.ended("Claude")); m.thing = ""
        for (era, ask) in [(Access.Era.device, "Mac and access your data."), (.classic, "computer using accessibility features.")] { m.era = era; m.look(now: true); ok("\(Access.page(era)): one switch for all, and macOS asks", m.things == ["all", "shot"] && m.kind == .switch && m.asks && m.steps?.steps.count == 3 && "\(m.steps!.clip.n)".contains(ask) && "\(m.steps!.clip.n)".contains(Access.page(era))) }
        s.may = ["all"]; m.look(now: true); ok("allowed for all apps together", m.ok("all")); s.app.mayShoot = { false }; m.look(now: true); m.thing = ""; ok("then screenshots, where macOS asks once", m.what == "shot" && m.kind == .screen && m.asks); s.prefs.set(true, forKey: "askedShoot"); ok("after that the page opens", !m.asks); s.app.mayShoot = { true }
        let kinds: [StepBook.Kind] = [.first, .more, .switch, .screen], books = kinds.compactMap { StepBook.make($0, app: "T3 Code (Beta)", era: .perApp) }
        ok("no word is left open in any step or drawing", books.count == 4 && !books.contains { b in "\(b.clip.n)\(b.steps)".range(of: "\\{[a-z0-9]+\\}", options: .regularExpression) != nil } && books[0].steps[3].t.contains("T3 Code (Beta)"))
        let dutch = ["nl": ["ACCESSIBILITY_ADD_CHOOSE_APPS": "Kies apps"], "en": ["ACCESSIBILITY_ADD_CHOOSE_APPS": "Choose Apps"]] as [String: Any], words = StepBook.words(dutch, ["nl-NL"])
        ok("the steps use the words of the Mac, and English where one is missing", words == ["choose": "Kies apps"] && StepBook.make(.first, app: "Claude", era: .perApp, mac: words)!.steps[2].t == "Click the blue “Kies apps”" && StepBook.make(.first, app: "Claude", era: .perApp, mac: [:])!.steps[2].t == "Click the blue “Choose Apps”")
        ok("macOS still has these words where Handful looks", Access.era(m.version) != .perApp || StepBook.mac["choose"] != nil)
        let scr = NSRect(x: 0, y: 0, width: 1440, height: 875), z = NSSize(width: 424, height: 480)
        func over(_ w: NSRect) -> (Bool, Bool) { let f = NSRect(origin: StepsCard.beside(w, z, in: scr), size: z); return (f.intersects(w), scr.contains(f)) }
        ok("the card: right of System Settings, else left of it, never over it", over(NSRect(x: 100, y: 200, width: 720, height: 600)) == (false, true) && over(NSRect(x: 700, y: 200, width: 720, height: 600)) == (false, true) && over(.zero).1); ok("no room on either side: still on the screen", over(NSRect(x: 360, y: 100, width: 720, height: 700)).1)

        // Shortcuts
        m.taken = { $0 == Combo(key: kVK_ANSI_C, mods: cmdKey) ? "every app, to copy" : nil }; m.record(.main(.open)); m.take(press(1)); ok("waits for good keys", m.recording != nil && m.note == "Use it together with ⌘, ⌥ or ⌃.")
        m.take(press(7, .option)); ok("already used by Handful: it says for what", m.recording != nil && m.note == "⌥X is already used for “Take screenshot, add to chat”. Press other keys."); m.take(press(8, .command)); ok("used by something else: it says by what", m.recording != nil && m.note == "⌘C is used by every app, to copy. Press other keys.")
        m.take(press(53)); ok("Esc keeps the old ones", m.recording == nil && m.key(.open) == "⌥S"); m.record(.main(.open)); m.record(.main(.open)); ok("a second click too", m.recording == nil)
        // With Control and Command: the real keys would be taken away for a moment from the Handful you are using
        m.record(.main(.open)); m.take(press(5, [.command, .option, .control])); ok("new keys work and are remembered", m.recording == nil && m.key(.open) == "⌃⌥⌘G" && m.note == "⌃⌥⌘G works from now on."); m.record(.app(1)); m.take(press(4, [.command, .option, .control])); ok("a key for one app", Slot.app(1).combo(s.prefs)?.label == "⌃⌥⌘H")
        let all = Set(1...4 as ClosedRange<UInt32>); s.app.turn(claude, on: false); ok("the key of an app that is off does nothing, and is kept", s.keys.now[11] == nil && Slot.app(1).combo(s.prefs) != nil); s.app.turn(claude, on: true); ok("turned on again: it works again", s.keys.now[11]?.label == "⌃⌥⌘H")
        s.app.turn(claude, on: false); m.record(.main(.open)); m.take(press(4, [.command, .option, .control])); ok("you can use those keys for something else meanwhile", m.key(.open) == "⌃⌥⌘H" && Slot.app(1).combo(s.prefs) == nil); s.app.turn(claude, on: true)
        m.record(.main(.shoot)); m.take(press(1, .option)); ok("⌥S for something else", m.key(.shoot) == "⌥S"); m.normal(); ok("Restore Defaults, also when one has the keys of another", m.keys == ["open": "⌥S", "newest": "⌥⇧S", "shoot": "⌥X", "choose": "⌥⇧X"] && Set(s.keys.now.keys) == all && m.note.hasPrefix("Back to"))
        m.record(.main(.choose)); m.take(press(5, [.command, .option, .control])); s.keys.others = [.choose]; m.normal(); ok("one of them is taken: nothing changes, and all still work", m.key(.choose) == "⌃⌥⌘G" && Set(s.keys.now.keys) == all && m.note == "⌥⇧X can't be used: another app has it. Your shortcuts stay as they were."); s.keys.others = []
        m.lost = { $0 == .open ? "ś" : $0 == .shoot ? "ź" : nil }; m.keepLetters(); ok("“Use ⌃⌥ Instead” changes only the ones where you lose a letter", m.keys == ["open": "⌃⌥S", "newest": "⌥⇧S", "shoot": "⌃⌥X", "choose": "⌃⌥⌘G"] && Set(s.keys.now.keys) == all && m.losing.isEmpty && m.note == "Changed. Your letters work again."); m.lost = { _ in nil }; m.normal()
        m.record(.main(.open)); m.take(press(5, [.command, .option, .control])); m.record(.app(1)); m.take(press(4, [.command, .option, .control]))
        // The card next to System Settings
        s.app.showCard(); s.app.card?.close(); ok("closing the card brings Permissions back", s.app.card == nil && s.app.settings != nil && m.part == .permissions); s.app.showCard(); m.part = .about; s.app.shoot(); ok("you go on while the card is open: it goes, and Settings stays away", s.app.card == nil && m.part == .about)
        s.wait { !s.box.got.isEmpty || !s.said.isEmpty }; s.reset()
        m.record(.app(1)); m.take(press(51)); ok("⌫ removes it", Slot.app(1).combo(s.prefs) == nil && m.note == "Removed."); s.app.pause(true)
        let mine = [Combo(key: kVK_Space, mods: cmdKey)]; ok("knows who has a key", Taken.by(mine[0], system: mine) == "macOS" && Taken.by(Combo(key: kVK_ANSI_V, mods: cmdKey), system: []) == "every app, to paste" && Taken.by(Combo(key: kVK_Space, mods: optionKey), system: []) { _ in true } == "ChatGPT and Gemini" && Taken.by(Combo(key: kVK_Space, mods: optionKey), system: []) { $0 == gemini } == "Gemini" && [Combo.open, .newest, .shoot, .choose].allSatisfy { Taken.by($0, system: []) { _ in true } == nil })
        let boards = (TISCreateInputSourceList([kTISPropertyInputSourceType: kTISTypeKeyboardLayout] as CFDictionary, true)?.takeRetainedValue() as? [TISInputSource] ?? []).compactMap { Letters.layout($0) }
        func lose(_ n: String) -> [String?]? { boards.first { $0.name == n }.map { b in [Combo.open, .shoot].map { Letters.lost($0, b) } } }
        ok("a Polish keyboard loses ś and ź, a U.S. one nothing (\(boards.count) keyboards read)", boards.count > 100 && lose("Polish") == ["ś", "ź"] && lose("U.S.") == [nil, nil]); ok("with Control added no letter is lost on any keyboard", !boards.contains { b in Letters.lost(Combo(key: kVK_ANSI_S, mods: optionKey | controlKey), b) != nil })

        // The window
        var logins: [Bool] = []; m.setLogin = { logins.append($0) }; m.login = { logins.last == true ? .requiresApproval : .notRegistered }; m.turnLogin(true); ok("macOS keeps it off: it says where to turn it on", logins == [true] && m.said.contains("Login Items")); m.setLogin = { _ in throw CocoaError(.userCancelled) }; m.turnLogin(false); ok("it fails: it says where to look", m.said.hasPrefix("Couldn't change it."))
        m.part = .about; m.part = .shortcuts; ok("opens where you were last, without old messages", SettingsModel(s.app).part == .shortcuts && m.said.isEmpty && m.note.isEmpty)
        let win = SettingsWindow(m); var highs: [CGFloat] = []
        for p in Part.allCases {
            m.part = p; let need = NSHostingView(rootView: SettingsRoot(m: m)).fittingSize.height
            func right() -> Bool { win.title == p.rawValue && win.toolbar?.selectedItemIdentifier?.rawValue == p.rawValue && win.contentLayoutRect.width == 680 && abs(win.contentLayoutRect.height - need) < 1 }
            s.wait(right); highs.append(need); ok("\(p.rawValue): the title, the button on top and the height follow (\(Int(need)) high)", right())
        }
        ok("each part is as high as it needs", Set(highs.map { Int($0) }).count >= 5 && highs.allSatisfy { $0 > 200 && $0 < 780 })
        // Presses what is in the window, the way VoiceOver does. The window stands far off the screen
        NSApp.perform(NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: true as NSNumber, with: "AXEnhancedUserInterface" as NSString); win.setFrameOrigin(NSPoint(x: -9000, y: -9000)); win.orderFrontRegardless()
        func get(_ o: NSObject, _ k: String) -> Any? { let q = NSSelectorFromString(k); return o.responds(to: q) ? o.perform(q)?.takeUnretainedValue() : nil }
        func inside(_ v: Any, _ deep: Int = 0) -> [NSObject] { guard deep < 40, let e = v as? NSObject else { return [] }; return [e] + ((get(e, "accessibilityChildren") as? [Any]) ?? []).flatMap { inside($0, deep + 1) } }
        func label(_ e: NSObject) -> String { (get(e, "accessibilityLabel") as? String ?? "") + (get(e, "accessibilityTitle") as? String ?? "") }
        func find(_ role: String, _ n: String) -> NSObject? { inside(win.contentView!).first { get($0, "accessibilityRole") as? String == role && label($0).hasPrefix(n) } }
        func see(_ part: Part) { m.part = part; RunLoop.main.run(until: Date().addingTimeInterval(0.15)) }
        /// Presses it and waits until this is so.
        func click(_ role: String, _ n: String, _ then: () -> Bool) -> Bool { s.wait { find(role, n) != nil }; guard let e = find(role, n) else { print("      not in the window: \(n)"); return false }; _ = (e as AnyObject).accessibilityPerformPress?(); s.wait(then); return then() }
        let set = s.app.choices, box = "AXCheckBox", button = "AXButton"; s.here = [t3, claude, gpt]; s.may = ["T3"]; m.era = .perApp; m.look(now: true); set.home = nil; m.set {}
        see(.apps); ok("Apps: a switch turns that app off, and on", click(box, "Claude") { !set.isOn(claude) } && click(box, "Claude") { set.isOn(claude) }); ok("the switch for the browser", click(box, "AI chats in the browser") { set.web } && click(box, "AI chats in the browser") { !set.web })
        ok("the three pictures change the rule", click(button, "Always the same") { set.rule == .same && set.home != nil } && click(button, "Ask each time") { set.rule == .ask } && click(button, "Last used") { set.rule == .last })
        ok("an app that is not here can't be turned on", get(find(box, "Gemini")!, "accessibilityLabel") != nil && (find(box, "Gemini")! as AnyObject).isAccessibilityEnabled?() == false); ok("“Let Handful Add…” goes to the steps of that app", click(button, "Let Handful Add") { m.part == .permissions && m.what == "Claude" })
        s.wait { find(button, "Let Handful add to T3 Code") != nil }; ok("Permissions: says out loud what is allowed", find(button, "Let Handful add to T3 Code, allowed") != nil && find(button, "Let Handful add to Claude, not allowed") != nil); ok("a click on another one shows its steps", click(button, "Let Handful add to ChatGPT") { m.what == "ChatGPT" })
        see(.shortcuts); ok("Shortcuts: a click waits for new keys, a second click stops", click(button, "Add new screenshots") { m.recording == .main(.newest) } && click(button, "Add new screenshots") { m.recording == nil })
        see(.screenshots); ok("Screenshots: copied pictures off, and on", click(box, "Also save pictures you copy") { !set.saves } && click(box, "Also save pictures you copy") { set.saves }); ok("7 days", click("AXRadioButton", "7 days") { set.days == 7 })
        see(.general); ok("General: dark, light, and the same as the Mac", click(button, "Dark") { m.look == 2 } && click(button, "Light") { m.look == 1 } && click(button, "Same as the Mac") { m.look == 0 })
        see(.how); ok("How it works: six clips, and a way to all keys", inside(win.contentView!).filter { $0 is ClipView }.count == 6 && click(button, "Show All Keys") { m.part == .shortcuts }); see(.about); ok("About: both buttons, and no link that leads nowhere", find(button, "Tell Me What Is Missing") != nil && find(button, "See the Code") != nil)
        m.record(.main(.open)); win.close(); ok("closing the window while it waits for keys: they work again", m.recording == nil && !win.isVisible); m.part = .about
        let scenes = RuleScene.all([t3, claude], rule: .last, to: claude, web: false); ok("the moving picture plays your rule", scenes.count == 3 && scenes[0].end == .app(1) && scenes[0].said.contains("Claude, the one you used last") && RuleScene.all([t3, claude], rule: .ask, to: claude, web: false)[0].asks && RuleScene.all([t3, claude], rule: .ask, to: claude, web: true)[0].end == .stay && RuleScene.all([], rule: .last, to: nil, web: false)[0].end == .copied && RuleScene.all([t3], rule: .ask, to: t3, web: false)[0].asks == false)
        ok("the pictures and clips are in the app", Res.clips != nil && (1...4).allSatisfy { Res.url("making/make\($0).jpg") != nil } && ChatApp.all.allSatisfy { Res.url("apps/\($0.name.lowercased()).png") != nil })
        // The menu: where it goes
        s.may = []; s.app.choices.remember(claude.bundles[0]); let menu = NSMenu(); s.app.menuNeedsUpdate(menu); ok("the menu says where ⌥X goes, and has Settings", menu.items.contains { $0.title.hasPrefix("Take Screenshot, Add to Claude") } && menu.items.contains { $0.title == "Settings…" && $0.keyEquivalent == "," } && menu.items.count == 8); s.end()
        try? fm.removeItem(at: tmp); return bad
    }

    /// A picture of a real window that stands far off the screen, so the moving pictures are in it too. macOS lets an app do that with its own windows.
    static func photo(_ w: NSWindow) -> CGImage? {
        typealias Take = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let f = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { return nil }; let take = unsafeBitCast(f, to: Take.self)
        func now() -> CGImage? { take(.null, 8, UInt32(w.windowNumber), 1)?.takeRetainedValue() }
        // macOS gets the picture a moment later: wait until the size is right and there is something in it.
        func full(_ i: CGImage) -> Bool { let r = NSBitmapImageRep(cgImage: i); guard abs(CGFloat(i.height) / CGFloat(i.width) - w.frame.height / w.frame.width) < 0.01 else { return false }; return (1...9).contains { k in Set(stride(from: 5, to: i.width, by: 9).map { r.colorAt(x: $0, y: i.height * k / 10)?.description ?? "" }).count > 3 } }
        w.setFrameOrigin(NSPoint(x: -9000, y: -9000)); w.orderFrontRegardless(); w.displayIfNeeded(); defer { w.orderOut(nil) }
        let t = Date(); repeat { RunLoop.main.run(until: Date().addingTimeInterval(0.1)) } while !(now().map(full) ?? false) && Date().timeIntervalSince(t) < 3
        RunLoop.main.run(until: Date().addingTimeInterval(0.15)); return now().flatMap { full($0) ? $0 : nil }
    }

    /// Draws every part of the window, the card and the row to pictures. No window comes on the screen.
    static func renderSettings(_ to: URL, _ shots: [Shot]) {
        func shot(_ w: NSWindow, _ n: String, _ dark: Bool) {
            guard let i = photo(w) else { print("no picture of", n); return }
            try! NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:])!.write(to: to.appendingPathComponent(n + (dark ? "-dark" : "-light") + ".png"))
        }
        func save(_ v: NSView, _ n: String, _ dark: Bool) {
            let w = NSWindow(contentRect: NSRect(origin: .zero, size: v.fittingSize), styleMask: [.borderless], backing: .buffered, defer: false); w.isReleasedWhenClosed = false; w.appearance = NSAppearance(named: dark ? .darkAqua : .aqua); w.contentView = v; shot(w, n, dark); w.contentView = nil
        }
        let t3 = ChatApp.all[0], claude = ChatApp.all[1], gpt = ChatApp.all[2]
        // "--render <folder> light settings": one half, so both can run side by side
        for dark in [false, true] where !CommandLine.arguments.contains(dark ? "light" : "dark") {
            let d = Desk("draw\(dark)", here: [t3, claude, gpt]), m = d.app.model; d.may = ["T3"]; d.app.choices.remember(claude.bundles[0]); m.era = .perApp; m.version = OperatingSystemVersion(majorVersion: 27, minorVersion: 3, patchVersion: 0); m.login = { .enabled }; m.look(now: true)
            let win = SettingsWindow(m); win.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            for p in Part.allCases { m.part = p; RunLoop.main.run(until: Date().addingTimeInterval(0.1)); shot(win, "\(Part.allCases.firstIndex(of: p)! + 1)-\(p.rawValue)", dark) }
            m.part = .apps; m.choose(.same); save(NSHostingView(rootView: SettingsRoot(m: m)), "1-Apps-same", dark); m.choose(.ask); d.app.choices.web = true; save(NSHostingView(rootView: SettingsRoot(m: m)), "1-Apps-ask-web", dark); m.choose(.last)
            m.part = .permissions; m.thing = "T3"; save(NSHostingView(rootView: SettingsRoot(m: m)), "2-Permissions-allowed", dark); m.thing = "shot"; d.app.mayShoot = { false }; m.look(now: true); save(NSHostingView(rootView: SettingsRoot(m: m)), "2-Permissions-shot", dark)
            m.era = .classic; m.version = OperatingSystemVersion(majorVersion: 26, minorVersion: 6, patchVersion: 0); m.thing = "all"; d.may = []; m.look(now: true); save(NSHostingView(rootView: SettingsRoot(m: m)), "2-Permissions-26", dark)
            m.era = .perApp; m.thing = "Claude"; save(NSHostingView(rootView: CardView(m: m) {}), "card", dark)
            m.part = .shortcuts; m.lost = { $0 == .open ? "ś" : $0 == .shoot ? "ź" : nil }; m.keyboard = { "Polish" }; m.record(.main(.newest)); save(NSHostingView(rootView: SettingsRoot(m: m)), "3-Shortcuts-polish", dark); m.stop()
            save(NSHostingView(rootView: ChooserView(c: Chooser([.app(t3), .app(claude), .app(gpt), .browser], last: 1, picture: shots[0].url, count: 1) { _ in })), "row", dark); save(NSHostingView(rootView: ChooserView(c: Chooser([.app(t3), .app(claude)], last: 0, picture: shots[4].url, count: 3) { _ in })), "row-two", dark); d.end()
        }
    }
}
extension ChatApp: Hashable { func hash(into h: inout Hasher) { h.combine(name) } }
