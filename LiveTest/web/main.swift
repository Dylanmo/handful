import AppKit
import ImageIO
import UniformTypeIdentifiers

// Does what Handful does when you copy in a browser, on a clipboard with a name of its own. web.sh builds and uses it.
// put samples <folder>            made-up pictures
// put copy <clipboard> <file>...  Handful's own code: the same files, in the same order
// put text <clipboard> <words>    to check that the test browser really reads this clipboard
// put end <clipboard>
let args = Array(CommandLine.arguments.dropFirst())
_ = NSApplication.shared
func encoded(_ png: Data, _ t: UTType) -> Data { let d = NSMutableData(), o = CGImageDestinationCreateWithData(d, t.identifier as CFString, 1, nil)!; CGImageDestinationAddImage(o, NSBitmapImageRep(data: png)!.cgImage!, nil); CGImageDestinationFinalize(o); return d as Data }
switch args[0] {
case "samples":
    let d = URL(fileURLWithPath: args[1]); try! FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
    for i in 1...11 { try! SelfTest.picture(300 + i * 10, 200, hue: CGFloat(i) / 12, text: "\(i)").write(to: d.appendingPathComponent("handful-check-\(i).png")) }
    let p = SelfTest.picture(640, 400, hue: 0.3, text: "k")
    try! encoded(p, .jpeg).write(to: d.appendingPathComponent("kind.jpg")); try! encoded(p, .heic).write(to: d.appendingPathComponent("kind.heic"))
    try! SelfTest.picture(900, 30000, text: "t").write(to: d.appendingPathComponent("tall.png")); try! SelfTest.picture(12000, 700, text: "w").write(to: d.appendingPathComponent("wide.png"))
    try! SelfTest.picture(6500, 5500, noise: true).write(to: d.appendingPathComponent("over100mb.png"))
case "copy":
    let shots = args.dropFirst(2).map { p -> Shot in let u = URL(fileURLWithPath: p); return Shot(url: u, date: Date(), bytes: (try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0, fromClipboard: false) }
    // As in the app: a browser is not one of the chat apps Handful knows
    let urls = App.files(Array(shots), [:], for: Browser.files, cache: FileManager.default.temporaryDirectory.appendingPathComponent("handful-web-cache"))
    Paster.write(urls, to: NSPasteboard(name: .init(args[1]))); print(urls.map(\.lastPathComponent).joined(separator: " "))
case "text": let b = NSPasteboard(name: .init(args[1])); b.clearContents(); b.setString(args[2], forType: .string)
case "end": NSPasteboard(name: .init(args[1])).releaseGlobally()
default: exit(2)
}
