import AppKit

/// The chat apps Handful knows by name. In every other app, and in a browser, it copies and you press ⌘V. That needs no permission at all.
struct ChatApp: Equatable {
    let name, full: String, bundles: [String]
    let image, message: Int, files: Int?        // bytes per picture, bytes per message, pictures in one go
    var cuts = false                            // very long pictures go in parts that can be read (Parts.swift)
    var box: String? = nil                      // what the app calls its message box. With this name Handful finds the box also when the cursor is somewhere else, and the strip grows out of it
    var fresh: String? = nil                                  // the app's own link to an empty chat, for ⌥⇧X. Needs no permission
    private static let mb = 1024 * 1024

    static let t3 = ChatApp(name: "T3", full: "T3 Code", bundles: [App.t3], image: Limits.image, message: Limits.message, files: 100, box: "composer")
    /// The other numbers are from the help pages, read on 30 Dec 2026. Where a page gives none for a whole message there is no limit here.
    static let all = [t3,
        ChatApp(name: "Claude", full: "Claude", bundles: ["com.anthropic.claudefordesktop"], image: 10 * mb, message: .max, files: 20, cuts: true, box: "ProseMirror", fresh: "claude://claude.ai/new?surface=chat"),       // one help page says 30 MB or 500 MB, another 10: the careful one
        ChatApp(name: "ChatGPT", full: "ChatGPT", bundles: ["com.openai.codex", "com.openai.chat"], image: 20 * mb, message: .max, files: 20, fresh: "codex://threads/new?mode=chat"),     // the new app and ChatGPT Classic. 20 in one message since 13 Feb 2026, a plan may allow fewer. The link opens Chat, never Work or Codex
        ChatApp(name: "Gemini", full: "Gemini", bundles: ["com.google.GeminiMacOS"], image: 100 * mb, message: .max, files: 10)]
    static func of(_ bundle: String?) -> ChatApp? { bundle.flatMap { b in all.first { $0.bundles.contains(b) } } }

    /// The one that is on this Mac. A Mac can have both ChatGPT apps, so the app itself comes first when it is open.
    func here(_ installed: (String) -> Bool = { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil }) -> String? { bundles.first(where: installed) }
    /// Said after copying or adding, never in the way: an app may take more than its help page says.
    func note(_ n: Int) -> String { files.map { n > $0 ? " \(name) may take only \($0) at a time." : "" } ?? "" }
}
