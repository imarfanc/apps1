import AppKit

let arguments = CommandLine.arguments
let app = NSApplication.shared
// Never launch the keyboard when a test was requested on a regular build.
if arguments.contains("--selftest") {
    fputs("Run ./build.sh --selftest to build the test bundle.\n", stderr)
    exit(2)
}
// --render <layout.json> <out.png> [width]: draw a layout without opening the app.
if let index = arguments.firstIndex(of: "--render") {
    guard arguments.count > index + 2 else { fputs("usage: --render <layout.json> <out.png> [width]\n", stderr); exit(2) }
    let width = arguments.count > index + 3 ? Double(arguments[index + 3]) ?? 800 : 800
    // --tooltip [label]: hover a key, Paste unless a label follows.
    let tooltipKey = arguments.firstIndex(of: "--tooltip").map { at in
        arguments.count > at + 1 && !arguments[at + 1].hasPrefix("--") ? arguments[at + 1] : "Paste"
    }
    do { try renderLayout(file: arguments[index + 1], to: arguments[index + 2], width: CGFloat(width), light: arguments.contains("--light"), tooltip: tooltipKey); exit(0) } catch {
        fputs("\(error)\n", stderr); exit(1)
    }
}
if let index = arguments.firstIndex(of: "--render-settings"), arguments.count > index + 1 {
    do {
        try renderSettings(to: arguments[index + 1], general: arguments.contains("--general"), light: arguments.contains("--light"), advanced: arguments.contains("--advanced"))
        exit(0)
    } catch { fputs("\(error)\n", stderr); exit(1) }
}
if let index = arguments.firstIndex(of: "--render-predictions"), arguments.count > index + 1 {
    do { try renderPredictionExample(to: arguments[index + 1], split: arguments.contains("--split")); exit(0) }
    catch { fputs("\(error)\n", stderr); exit(1) }
}
LegacyIdentity.migrate()
let delegate = AppDelegate()
app.delegate = delegate
// No Dock icon and no menu bar: a keyboard must never become the front app.
app.setActivationPolicy(.accessory)
app.run()
