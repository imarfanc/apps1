import AppKit

/// Pages opened before, newest first, with their favicons. Kept in recents.json, readable only by this user.
@MainActor final class Recents {
    struct Item: Codable, Equatable {
        var url: String, title: String
        var icon: Data? // A small PNG.
    }
    static let limit = 30
    private(set) var items: [Item] = []
    var onChange: (() -> Void)?
    private let file = ControlSocket.home.appendingPathComponent("recents.json")

    init() {
        guard let data = try? Data(contentsOf:file) else { return }
        items = (try? JSONDecoder().decode([Item].self, from:data)) ?? []
    }
    /// Puts a page on top. An icon it had stays until a new one arrives.
    func add(_ url: URL, title: String) {
        guard url.password == nil else { return } // Never write a password to disk.
        let key = url.absoluteString, old = items.first { $0.url == key }
        items.removeAll { $0.url == key }
        items.insert(Item(url:key, title:title, icon:old?.icon), at:0)
        items = Array(items.prefix(Self.limit))
        save()
    }
    /// Fills in what was found out after the page loaded, if the page is still listed.
    func update(_ url: URL, title: String, icon: Data?) {
        guard let index = items.firstIndex(where:{ $0.url == url.absoluteString }) else { return }
        if !title.isEmpty { items[index].title = title }
        if let icon { items[index].icon = icon }
        save()
    }
    func remove(_ item: Item) { items.removeAll { $0.url == item.url }; save() }
    func clear() { items = []; save() }
    private func save() {
        do {
            try FileManager.default.createDirectory(at:ControlSocket.home, withIntermediateDirectories:true, attributes:[.posixPermissions:0o700])
            try JSONEncoder().encode(items).write(to:file, options:.atomic)
            try FileManager.default.setAttributes([.posixPermissions:0o600], ofItemAtPath:file.path)
        } catch { NSLog("ArfanPeek1: recents could not be saved: \(error.localizedDescription)") }
        onChange?()
    }
}

/// Fetches a page's icon, trying each address in turn.
@MainActor enum Favicon {
    static func load(_ addresses: [String], for page: URL) async -> Data? {
        for address in addresses.prefix(6) {
            guard let url = URL(string:address), let data = await fetch(url, for:page), let png = png(data) else { continue }
            return png
        }
        return nil
    }
    private static func fetch(_ url: URL, for page: URL) async -> Data? {
        let most = 1 << 20
        switch url.scheme?.lowercased() {
        case "file":
            guard page.isFileURL, let size = try? url.resourceValues(forKeys:[.fileSizeKey]).fileSize, size <= most else { return nil }
            return try? Data(contentsOf:url)
        case "http", "https", "data":
            // No cookies: an icon is public.
            let session = URLSession(configuration:.ephemeral)
            defer { session.finishTasksAndInvalidate() }
            guard let (data, response) = try? await session.data(for:URLRequest(url:url, timeoutInterval:8)), data.count <= most,
                  (response as? HTTPURLResponse)?.statusCode ?? 200 < 400 else { return nil }
            return data
        default: return nil
        }
    }
    /// Any image macOS can read, SVG included, as a 64-pixel PNG.
    private static func png(_ data: Data) -> Data? {
        guard let image = NSImage(data:data), image.isValid, image.size.width > 0, image.size.height > 0,
              let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil, pixelsWide:64, pixelsHigh:64, bitsPerSample:8, samplesPerPixel:4,
                                            hasAlpha:true, isPlanar:false, colorSpaceName:.deviceRGB, bytesPerRow:0, bitsPerPixel:0),
              let context = NSGraphicsContext(bitmapImageRep:bitmap) else { return nil }
        let scale = 64 / max(image.size.width, image.size.height)
        let size = NSSize(width:image.size.width * scale, height:image.size.height * scale)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = context
        context.imageInterpolation = .high
        image.draw(in:NSRect(x:(64 - size.width)/2, y:(64 - size.height)/2, width:size.width, height:size.height))
        context.flushGraphics()
        return bitmap.representation(using:.png, properties:[:])
    }
}
