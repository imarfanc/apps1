import AppKit
import JavaScriptCore

/// Colors HTML with Shiki. It runs in JavaScriptCore, on its own queue: no web view, no network.
final class Highlighter: @unchecked Sendable {
    static let shared = Highlighter()
    private let queue = DispatchQueue(label:"shiki", qos:.userInitiated)
    private var context: JSContext? // Only touched on `queue`.
    private init() {}

    /// Text with its light and dark color, such as #24292e, or an empty color for plain text.
    struct Token: Sendable { let text: String, light: String, dark: String }

    /// Loads Shiki ahead of time, so the first preview is colored at once.
    func warm() { queue.async { _ = self.load() } }

    /// nil when Shiki can't color this; show it plain then.
    func tokens(_ html: String) async -> [Token]? {
        await withCheckedContinuation { done in
            queue.async {
                guard let json = self.load()?.objectForKeyedSubscript("highlight")?.call(withArguments:[html])?.toString(),
                      let rows = try? JSONDecoder().decode([[String]].self, from:Data(json.utf8)), rows.allSatisfy({ $0.count == 3 }) else {
                    done.resume(returning:nil); return
                }
                done.resume(returning:rows.map { Token(text:$0[0], light:$0[1], dark:$0[2]) })
            }
        }
    }
    private func load() -> JSContext? {
        if let context { return context }
        guard let file = Bundle.main.url(forResource:"shiki", withExtension:"js"), let source = try? String(contentsOf:file, encoding:.utf8) else { return nil }
        let context = JSContext()
        context?.exceptionHandler = { _, error in NSLog("ArfanPeek1: Shiki: \(error?.toString() ?? "unknown error")") }
        context?.evaluateScript(source)
        self.context = context
        return context
    }
}

extension NSColor {
    /// A color that follows light and dark mode.
    static func pair(_ light: String, _ dark: String) -> NSColor {
        func parse(_ hex: String) -> NSColor {
            guard hex.count == 7, let value = Int(hex.dropFirst(), radix:16) else { return .labelColor }
            return NSColor(srgbRed:Double(value >> 16 & 255)/255, green:Double(value >> 8 & 255)/255, blue:Double(value & 255)/255, alpha:1)
        }
        let light = parse(light), dark = parse(dark)
        return NSColor(name:nil) { $0.bestMatch(from:[.aqua,.darkAqua]) == .darkAqua ? dark : light }
    }
}
