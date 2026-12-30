import AppKit

/// Handful knows the browser, not the website in it. So it asks nothing and presses nothing: it copies, and you press ⌘V.
/// The one thing it does for a browser: a HEIC screenshot goes as PNG or JPEG, because a chat website may not take HEIC.
enum Browser {
    /// Every app that macOS lets open a web page.
    static func isOne(_ bundle: String?) -> Bool {
        guard let bundle else { return false }
        return NSWorkspace.shared.urlsForApplications(toOpen: URL(string: "https://example.org")!).contains { Bundle(url: $0)?.bundleIdentifier == bundle }
    }
    /// No limits of its own: every website has others. So only the kind of file is changed.
    static let files = ChatApp(name: "the browser", full: "the browser", bundles: [], image: .max, message: .max, files: nil)
}
