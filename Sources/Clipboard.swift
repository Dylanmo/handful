import AppKit
import ApplicationServices
import Carbon.HIToolbox

/// Watches the clipboard for new pictures. It looks at the kind of data first and never reads text.
final class ClipboardWatcher {
    private let board: NSPasteboard
    private var seen: Int
    private var timer: Timer?
    private let work = DispatchQueue(label: "handful.clipboard", qos: .utility)
    var onPicture: (Data) -> Void = { _ in }

    init(board: NSPasteboard = .general) { self.board = board; seen = board.changeCount }

    func start() {
        let t = Timer(timeInterval: 0.4, repeats: true) { [weak self] _ in self?.check() }
        t.tolerance = 0.15
        RunLoop.main.add(t, forMode: .common); timer = t
    }
    /// Call after Handful itself wrote to the clipboard, so it does not catch its own pictures.
    func ignoreCurrent() { seen = board.changeCount }

    /// A screenshot is a bare picture. A copied file, or a picture copied from a web page, brings a link or HTML along.
    static func isScreenshot(_ types: [NSPasteboard.PasteboardType]) -> Bool {
        let t = Set(types.map(\.rawValue))
        guard t.contains("public.png") || t.contains("public.tiff") else { return false }
        return t.isDisjoint(with: ["public.file-url", "public.html", "public.url", "public.utf8-plain-text", "public.rtf", "org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType"])
    }

    private var turning: [Int: Data] = [:]      // TIFFs that are still being turned into a PNG
    private static func png(_ tiff: Data) -> Data? { NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) }

    /// With `now` everything on the clipboard is saved before this returns. Needed right before the strip opens or something is added: a screenshot from a moment ago is the one that is meant.
    func check(now: Bool = false) {
        // Another app first empties the clipboard and then fills it. Empty means: not there yet, look again.
        if board.changeCount != seen, !(board.types ?? []).isEmpty {
            seen = board.changeCount
            if Self.isScreenshot(board.types ?? []) {
                if let d = board.data(forType: .png) { onPicture(d) }
                else if let t = board.data(forType: .tiff) {
                    let n = seen; turning[n] = t
                    if !now { work.async { [weak self] in let d = Self.png(t); DispatchQueue.main.async { if self?.turning.removeValue(forKey: n) != nil, let d { self?.onPicture(d) } } } }
                }
            }
        }
        if now { let left = turning.sorted { $0.key < $1.key }; turning = [:]; left.forEach { if let d = Self.png($0.value) { onPicture(d) } } }
    }
}

/// Handful borrows the clipboard to paste, and gives it back. Adding twice in a row is one loan: what goes back is what was there before the first.
final class Loan {
    private let board: NSPasteboard
    private var old: [NSPasteboardItem] = [], mine = -1
    init(_ board: NSPasteboard = .general) { self.board = board }
    var running: Bool { board.changeCount == mine }
    func has(_ turn: Int) -> Bool { running && turn == mine }
    /// Puts the files on the clipboard. The number that comes back belongs to this turn.
    func take(_ urls: [URL]) -> Int { if !running { old = Paster.snapshot(board) }; Paster.write(urls, to: board); Paster.passing(board); mine = board.changeCount; return mine }
    /// Not when something new was copied meanwhile, or when a later turn is still busy.
    func giveBack(_ turn: Int) -> Bool { guard has(turn) else { return false }; Paster.restore(old, to: board); Paster.passing(board); old = []; mine = -1; return true }
    /// Handful quits: now, not in a moment.
    func end() { if running { _ = giveBack(mine) } }
    /// The files stay on the clipboard, for the user to paste.
    func leave(_ turn: Int? = nil) { if turn == nil || turn == mine { old = []; mine = -1 } }
}

enum Paster {
    static func write(_ urls: [URL], to board: NSPasteboard = .general) {
        board.clearContents()
        board.writeObjects(urls.map { $0 as NSURL })
    }
    /// Asks clipboard managers not to keep this: the files are there for a moment, and what comes back they have already. See nspasteboard.org.
    static let transient = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")
    static func passing(_ board: NSPasteboard) { guard let t = board.types, !t.isEmpty, !t.contains(transient) else { return }; board.addTypes([transient], owner: nil); board.setData(Data(), forType: transient) }
    static func snapshot(_ board: NSPasteboard = .general) -> [NSPasteboardItem] {
        (board.pasteboardItems ?? []).map { old in
            let new = NSPasteboardItem()
            for t in old.types { if let d = old.data(forType: t) { new.setData(d, forType: t) } }
            return new
        }
    }
    static func restore(_ items: [NSPasteboardItem], to board: NSPasteboard = .general) {
        board.clearContents()
        if !items.isEmpty { board.writeObjects(items) }
    }
    /// Pastes with the app's own Edit > Paste, so permission for that one app is enough. A loose key press would need the whole Mac.
    static func paste(into pid: pid_t) -> Bool {
        let a = AXUIElementCreateApplication(pid); AXUIElementSetMessagingTimeout(a, 1.5)
        func get(_ e: AXUIElement, _ k: String) -> CFTypeRef? { var v: CFTypeRef?; return AXUIElementCopyAttributeValue(e, k as CFString, &v) == .success ? v : nil }
        func kids(_ e: AXUIElement) -> [AXUIElement] { get(e, kAXChildrenAttribute) as? [AXUIElement] ?? [] }
        if let bar = get(a, kAXMenuBarAttribute) {
            for item in kids(bar as! AXUIElement).flatMap(kids).flatMap(kids) where get(item, kAXMenuItemCmdCharAttribute) as? String == "V" && get(item, kAXMenuItemCmdModifiersAttribute) as? Int == 0 {
                if AXUIElementPerformAction(item, kAXPressAction as CFString) == .success { return true }
            }
        }
        guard Access.everywhere else { return false }       // an app without such a menu: only with the big permission
        pressCommandV(); return true
    }
    private static func pressCommandV() {
        let src = CGEventSource(stateID: .combinedSessionState)
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: down)
            e?.flags = .maskCommand
            e?.post(tap: .cghidEventTap)
        }
    }
}
