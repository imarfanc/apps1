import AppKit
import WebKit

/// Everything needed to identify one element. The JSON keys the CLI prints are these names.
struct Element: Codable {
    var url: String, title: String, frameURL: String?
    var selector: String, tag: String, role: String?, label: String?, path: String, text: String
    var style: [String:String]
    var x: Int, y: Int, width: Int, height: Int, viewportWidth: Int, viewportHeight: Int
    var html: String
    /// The whole outer HTML, when `html` had to be cut.
    var htmlFile: String?
    var screenshot: String?
    /// Why the screenshot is missing or shows only part of the element.
    var screenshotNote: String?

    static let htmlLimit = 20_000

    var details: [(String,String)] {
        var rows = [("URL",url),("Selector",selector)]
        if let frameURL { rows.append(("Frame URL",frameURL)) }
        if !title.isEmpty { rows.append(("Page title",title)) }
        rows.append(("Path",path))
        if let role { rows.append(("Role",role)) }
        if let label { rows.append(("Label",label)) }
        if !text.isEmpty { rows.append(("Text",text)) }
        rows.append(("Box","\(width)×\(height) at \(x),\(y) in a \(viewportWidth)×\(viewportHeight) viewport"))
        rows.append(("Style",style.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }.joined(separator:"; ")))
        if let screenshot { rows.append(("Screenshot",screenshot)) }
        if let screenshotNote { rows.append(("Screenshot note",screenshotNote)) }
        if let htmlFile { rows.append(("Full HTML",htmlFile)) }
        return rows
    }
    var summary: String {
        details.map { "\($0.0): \($0.1)" }.joined(separator:"\n") + "\nOuter HTML:\n" + html
    }
    @MainActor func copy(to pasteboard: NSPasteboard) {
        let item = NSPasteboardItem()
        item.setString(summary, forType:.string)
        if let screenshot, let png = try? Data(contentsOf:URL(fileURLWithPath:screenshot)) { item.setData(png, forType:.png) }
        pasteboard.clearContents()
        pasteboard.writeObjects([item])
    }
}

@MainActor enum Shots {
    static func file(_ kind: String, _ type: String) throws -> URL {
        let folder = ControlSocket.home.appendingPathComponent("shots")
        try FileManager.default.createDirectory(at:folder, withIntermediateDirectories:true, attributes:[.posixPermissions:0o700])
        let format = DateFormatter()
        format.locale = Locale(identifier:"en_US_POSIX"); format.dateFormat = "yyyyMMdd-HHmmss-SSS"
        return folder.appendingPathComponent("\(kind)-\(format.string(from:Date()))-\(UUID().uuidString.prefix(4)).\(type)")
    }
    static func take(_ web: WKWebView, _ kind: String, rect: CGRect? = nil) async throws -> String {
        let settings = WKSnapshotConfiguration()
        if let rect { settings.rect = rect }
        let image = try await web.takeSnapshot(configuration:settings)
        guard let tiff = image.tiffRepresentation, let png = NSBitmapImageRep(data:tiff)?.representation(using:.png, properties:[:]) else {
            throw Problem("The screenshot could not be made.")
        }
        let file = try file(kind, "png")
        try png.write(to:file)
        return file.path
    }
}
