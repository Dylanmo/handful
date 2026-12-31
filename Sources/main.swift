import AppKit
import ServiceManagement
let args = CommandLine.arguments
if args.contains("--selftest") { SelfTest.run() }
if let i = args.firstIndex(of: "--render"), args.count > i + 1 { SelfTest.render(to: args[i + 1]) }
if args.contains("--may-shoot") { exit(CGPreflightScreenCaptureAccess() ? 0 : 1) }
// What this Mac allows, for support: open -n -g Handful.app --args --status <file>
if let i = args.firstIndex(of: "--status"), args.count > i + 1 {
    let v = ProcessInfo.processInfo.operatingSystemVersion
    func version(_ b: Bundle?) -> String { b?.infoDictionary?["CFBundleShortVersionString"] as? String ?? "not found" }
    let t3 = NSWorkspace.shared.urlForApplication(withBundleIdentifier: App.t3).flatMap { Bundle(url: $0) }
    let s = "Handful \(version(.main))\nT3 Code \(version(t3))\nmacOS \(v.majorVersion).\(v.minorVersion).\(v.patchVersion)\npage: \(Access.page(Access.era()))\nmay work with T3: \(Access.may(App.t3))\nmay work with all apps: \(Access.everywhere)\n\(ChatApp.all.dropFirst().compactMap { c in c.here().map { "may work with \(c.name): \(Access.may($0))\n" } }.joined())may take a screenshot: \(Access.mayShoot())\nopens at login: \(SMAppService.mainApp.status == .enabled)\n"
    try? s.write(toFile: args[i + 1], atomically: true, encoding: .utf8); exit(0)
}
let app = NSApplication.shared
var delegate = App()
// Own samples and own settings, for a demo or a test: --demo <folder with a "saved" folder in it>
if let i = args.firstIndex(of: "--demo"), args.count > i + 1 {
    let d = URL(fileURLWithPath: args[i + 1]), p = UserDefaults(suiteName: "handful.demo")!
    p.removePersistentDomain(forName: "handful.demo"); p.set(true, forKey: "started"); p.set(true, forKey: "guided")
    // The test reads which keys arrived. Only in a demo, never in normal use.
    let log = d.appendingPathComponent("keys.txt"); var seen: [String] = []
    NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in seen.append("\(e.keyCode)"); try? seen.joined(separator: " ").write(to: log, atomically: true, encoding: .utf8); return e }
    delegate = App(store: Store(savedFolder: d.appendingPathComponent("saved"), base: d.appendingPathComponent("base"), defaults: p), prefs: p, cache: d.appendingPathComponent("cache"))
    var atLogin = false; delegate.model.login = { atLogin ? .enabled : .notRegistered }; delegate.model.setLogin = { atLogin = $0 }     // a test copy never starts with the Mac
    let story = d.appendingPathComponent("said.txt"); var told = ""      // what it says and how it went, for the test
    func note(_ s: String) { DispatchQueue.main.async { told += s + "\n"; try? told.write(to: story, atomically: true, encoding: .utf8) } }
    if !args.contains("--try") { delegate.onSay = { note("says: " + $0) } }; delegate.chat.trace = note      // --try is for a person: the messages stay on the screen
}
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
