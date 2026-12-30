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

    func check() {
        guard board.changeCount != seen else { return }
        seen = board.changeCount
        guard Self.isScreenshot(board.types ?? []) else { return }
        let png = board.data(forType: .png), tiff = png == nil ? board.data(forType: .tiff) : nil
        work.async { [weak self] in
            guard let d = png ?? tiff.flatMap({ NSBitmapImageRep(data: $0)?.representation(using: .png, properties: [:]) }) else { return }
            DispatchQueue.main.async { self?.onPicture(d) }
        }
    }
}

enum Paster {
    static func write(_ urls: [URL], to board: NSPasteboard = .general) {
        board.clearContents()
        board.writeObjects(urls.map { $0 as NSURL })
    }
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
