import AppKit
import ApplicationServices

/// macOS wants the user's permission before Handful may touch another app. Where that lives, and how big it is, depends on the version of macOS. The steps for it are in Steps.swift.
enum Access {
    enum Era: Equatable {
        case classic        // up to macOS 26: Accessibility, one switch for everything
        case device         // macOS 27.0 to 27.2: the same switch, now called Device Control and Data Access
        case perApp         // from macOS 27.3: System & App Protection Override, and an app can ask for one app only
    }
    static func era(_ v: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion) -> Era { v.majorVersion < 27 ? .classic : v.majorVersion == 27 && v.minorVersion < 3 ? .device : .perApp }

    /// New in the macOS 27.3 SDK. Written out, so Handful also builds with an older Xcode.
    private static let target = "AXTrustedCheckOptionTargetBundleIdentifier", allApps = "*"

    /// May Handful work with this app? Never remembered: the user can change it at any time.
    static func may(_ bundle: String?) -> Bool {
        if #available(macOS 27.3, *) { return AXIsProcessTrustedWithOptions([target: bundle ?? allApps] as CFDictionary) }
        return AXIsProcessTrusted()
    }
    static var everywhere: Bool { may(nil) }
    /// Lets macOS ask. From 27.3 only for this one app, not for the whole Mac.
    static func ask(_ bundle: String) {
        var o: [String: Any] = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
        if #available(macOS 27.3, *) { o[target] = bundle }
        _ = AXIsProcessTrustedWithOptions(o as CFDictionary)
    }
    static func page(_ e: Era) -> String { switch e { case .classic: return "Accessibility"; case .device: return "Device Control and Data Access"; case .perApp: return "System & App Protection Override" } }
    static let settings = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility")!

    // MARK: Taking a screenshot itself. Only for that one shortcut, so Handful asks when you use it for the first time, not before.

    static let screenPage = "Screen & System Audio Recording"
    static let screenSettings = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_ScreenCapture")!
    /// A running app may keep an old answer. A fresh copy of Handful that only asks this knows the real one.
    static func mayShoot() -> Bool {
        if CGPreflightScreenCaptureAccess() { return true }
        guard let u = Bundle.main.executableURL else { return false }
        let p = Process(); p.executableURL = u; p.arguments = ["--may-shoot"]; guard (try? p.run()) != nil else { return false }; p.waitUntilExit(); return p.terminationStatus == 0
    }

    /// Desktop, Documents or iCloud Drive: where the Mac saves screenshots.
    static let filesSettings = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_FilesAndFolders")!
}
