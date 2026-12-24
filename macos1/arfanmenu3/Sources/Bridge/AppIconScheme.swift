import AppKit
import WebKit

/// Serves app icons to a page as ordinary images: `menu3-icon:///Applications/Safari.app?size=112`.
///
/// The App Launcher shows hundreds of icons, too many to send as data URLs over the
/// Web Bridge. As a URL scheme, WebKit loads, decodes and caches them itself,
/// lazily, and the page keeps no icon state. Only paths `allows` accepts are
/// served, so a page can draw the icons of the apps it was given and nothing else.
@MainActor
final class AppIconScheme: NSObject, WKURLSchemeHandler {
    static let scheme = "menu3-icon"
    private static let cache = NSCache<NSString, NSData>()
    private static let queue = DispatchQueue(label: "menu3.app-icons", qos: .userInitiated, attributes: .concurrent)

    private let allows: (String) -> Bool
    /// Tasks waiting for an icon that WebKit has not stopped. Answering a
    /// stopped task raises an exception.
    private var pending: [ObjectIdentifier: WKURLSchemeTask] = [:]

    init(allows: @escaping (String) -> Bool) {
        self.allows = allows
    }

    /// The URL for one app's icon at a size in pixels, for tests and Swift callers.
    static func url(path: String, pixels: Int) -> URL? {
        var parts = URLComponents()
        parts.scheme = scheme
        parts.host = ""
        parts.path = path
        parts.queryItems = [URLQueryItem(name: "size", value: String(pixels))]
        return parts.url
    }

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url, let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.path.hasSuffix(".app"), allows(parts.path) else {
            return task.didFailWithError(URLError(.fileDoesNotExist))
        }
        let requested = parts.queryItems?.first { $0.name == "size" }?.value.flatMap(Int.init) ?? 128
        let pixels = min(max(requested, 16), 512)
        let key = "\(parts.path)@\(pixels)"
        if let png = Self.cache.object(forKey: key as NSString) { return Self.answer(task, url: url, png: png as Data) }

        let id = ObjectIdentifier(task)
        pending[id] = task
        let path = parts.path
        Self.queue.async { [weak self] in
            let png = Self.render(path: path, pixels: pixels)
            DispatchQueue.main.async {
                guard let self, let task = self.pending.removeValue(forKey: id) else { return }
                guard let png else { return task.didFailWithError(URLError(.cannotDecodeContentData)) }
                Self.cache.setObject(png as NSData, forKey: key as NSString)
                Self.answer(task, url: url, png: png)
            }
        }
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {
        pending[ObjectIdentifier(task)] = nil
    }

    private static func answer(_ task: WKURLSchemeTask, url: URL, png: Data) {
        task.didReceive(URLResponse(url: url, mimeType: "image/png", expectedContentLength: png.count, textEncodingName: nil))
        task.didReceive(png)
        task.didFinish()
    }

    /// Draws into a bitmap context, not `lockFocus`, so it is safe off the main thread.
    nonisolated private static func render(path: String, pixels: Int) -> Data? {
        let icon = NSWorkspace.shared.icon(forFile: path)
        guard let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let rect = CGRect(x: 0, y: 0, width: pixels, height: pixels)
        var proposed = rect
        guard let image = icon.cgImage(forProposedRect: &proposed, context: nil, hints: nil) else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: rect)
        guard let output = context.makeImage() else { return nil }
        return NSBitmapImageRep(cgImage: output).representation(using: .png, properties: [:])
    }
}
