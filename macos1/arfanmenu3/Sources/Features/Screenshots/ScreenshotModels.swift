import AppKit
import ImageIO
import UniformTypeIdentifiers

/// What the picker chose: an area of one display, or one window.
enum ScreenshotTarget: Equatable {
    /// `rect` in global AppKit points (origin at the bottom left of the main
    /// display), inside the display `displayID`.
    case area(rect: CGRect, displayID: CGDirectDisplayID)
    case window(id: CGWindowID)
}

/// A shot as taken: the pixels and how many of them make a point, so the
/// file opens at its size on screen.
struct Screenshot {
    var image: CGImage
    var scale: CGFloat
    var pointSize: NSSize { NSSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale) }
}

/// How shots are named and saved, and how the card in the corner behaves.
/// Settings › Screenshots sets each one. Every field decodes with a default,
/// so a value saved by an older build still loads after a field is added.
struct ScreenshotOptions: Codable, Equatable {
    // ─── Defaults: what a fresh install starts with ─────────────────────────────
    //
    // The file name, before the extension. {date} becomes the day the shot was
    // taken as year.month.day (26.11.08), {time} the hour.minute.second
    // (03.01.04), and {app} the app the shot shows. The default gives
    // "ArfanMenu3-Screenshot-26.11.08 at 03.01.04.png".
    static let defaultFileName = "ArfanMenu3-Screenshot-{date} at {time}"
    // Seconds the card stays in the corner while the pointer is not on it.
    // 0 keeps it until it is closed.
    static let defaultCardSeconds = 6
    // How sharp JPEG and HEIC files are, from 0 (smallest file) to 1 (best
    // picture). PNG and TIFF always keep every pixel.
    static let compressionQuality = 0.9
    // Play a chime as each shot is taken. What the chime sounds like is tuned
    // at the top of ScreenshotSound.swift.
    static let defaultPlaySound = true
    // The longest stay Settings accepts (10 minutes), and the longest name.
    static let cardSecondsRange = 0...600
    static let maximumFileNameLength = 200
    // How many of the last areas the picker's L key goes through. 0 turns
    // remembering them off; Settings offers 1 to 10.
    static let defaultRecentAreas = 3
    static let recentAreasRange = 0...10
    // Seconds the picker's timer (T) counts down before shooting, 1 to 60.
    static let defaultTimerSeconds = 5
    static let timerSecondsRange = 1...60

    /// When a shot becomes a file.
    enum SaveWhen: String, Codable, CaseIterable {
        /// Only when Save is clicked (on the card or in the editor), or when
        /// the card leaves on its own or with ✕. Copying alone saves nothing,
        /// unless `saveAfterCopy` says so.
        case later
        /// As soon as it is taken, as before 1.12.
        case atOnce
    }

    /// What ✕ on the card does with the shot: keep it (save it, if it is not saved yet) or drop it.
    enum CloseAction: String, Codable, CaseIterable {
        /// Close the card and leave the file where it was saved.
        case keep
        /// Close the card and move the file to the Trash. The clipboard keeps the picture.
        case trash
        /// Show a menu with both.
        case ask
    }

    enum CardSize: String, Codable, CaseIterable {
        case small, medium, large
        /// The largest the card gets, in points. A shot keeps its shape inside it.
        var maximum: NSSize {
            switch self {
            case .small: NSSize(width: 160, height: 110)
            case .medium: NSSize(width: 220, height: 150)
            case .large: NSSize(width: 320, height: 220)
            }
        }
    }

    /// The bottom corner of the display the card sits in.
    enum CardSide: String, Codable, CaseIterable { case left, right }

    enum Format: String, Codable, CaseIterable {
        case png, jpeg, heic, tiff
        var fileExtension: String {
            switch self {
            case .png: "png"
            case .jpeg: "jpg"
            case .heic: "heic"
            case .tiff: "tiff"
            }
        }
        var type: UTType {
            switch self {
            case .png: .png
            case .jpeg: .jpeg
            case .heic: .heic
            case .tiff: .tiff
            }
        }
        /// JPEG and HEIC files here have no see-through pixels: a window's
        /// rounded corners and shadow are drawn on white instead.
        var isOpaque: Bool { self == .jpeg || self == .heic }
        /// Smaller files, at `compressionQuality`.
        var isLossy: Bool { self == .jpeg || self == .heic }
    }

    /// When a shot is saved; see `SaveWhen`.
    var saveWhen: SaveWhen = .later
    /// Copy on the card or in the editor also saves the shot (when it is not saved yet).
    var saveAfterCopy = false
    /// Put each shot on the clipboard as it is taken.
    var copyEachShot = true
    var closeAction: CloseAction = .keep
    var cardSize: CardSize = .medium
    var cardSide: CardSide = .right
    /// Seconds the card stays while the pointer is not on it; 0 keeps it until it is closed.
    var cardSeconds = Self.defaultCardSeconds
    var format: Format = .png
    /// The name pattern; see `defaultFileName`.
    var fileName = Self.defaultFileName
    /// Play the chime as each shot is taken.
    var playSound = Self.defaultPlaySound
    /// The tick when Copy is clicked on the card or in the editor.
    var playCopySound = true
    /// The sound when Save is clicked on the card or in the editor.
    var playSaveSound = true
    /// The sound when a shot is thrown away (Trash, or ✕ set to throw it away).
    var playDiscardSound = true

    /// Whether Settings has `kind`'s sound on.
    func plays(_ kind: ScreenshotSound.Kind) -> Bool {
        switch kind {
        case .shot: playSound
        case .copy: playCopySound
        case .save: playSaveSound
        case .discard: playDiscardSound
        }
    }
    /// How many last areas L goes through; 0 remembers none.
    var recentAreas = Self.defaultRecentAreas
    /// The timer's countdown, in seconds.
    var timerSeconds = Self.defaultTimerSeconds

    var isValid: Bool {
        Self.cardSecondsRange.contains(cardSeconds) && fileName.count <= Self.maximumFileNameLength
            && !fileName.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
            && Self.recentAreasRange.contains(recentAreas) && Self.timerSecondsRange.contains(timerSeconds)
    }

    init() {}

    private enum CodingKeys: String, CodingKey { case saveWhen, saveAfterCopy, copyEachShot, closeAction, cardSize, cardSide, cardSeconds, format, fileName, playSound, playCopySound, playSaveSound, playDiscardSound, recentAreas, timerSeconds }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        saveWhen = try values.decodeIfPresent(SaveWhen.self, forKey: .saveWhen) ?? .later
        saveAfterCopy = try values.decodeIfPresent(Bool.self, forKey: .saveAfterCopy) ?? false
        copyEachShot = try values.decodeIfPresent(Bool.self, forKey: .copyEachShot) ?? true
        closeAction = try values.decodeIfPresent(CloseAction.self, forKey: .closeAction) ?? .keep
        cardSize = try values.decodeIfPresent(CardSize.self, forKey: .cardSize) ?? .medium
        cardSide = try values.decodeIfPresent(CardSide.self, forKey: .cardSide) ?? .right
        cardSeconds = try values.decodeIfPresent(Int.self, forKey: .cardSeconds) ?? Self.defaultCardSeconds
        format = try values.decodeIfPresent(Format.self, forKey: .format) ?? .png
        fileName = try values.decodeIfPresent(String.self, forKey: .fileName) ?? Self.defaultFileName
        playSound = try values.decodeIfPresent(Bool.self, forKey: .playSound) ?? Self.defaultPlaySound
        // Before 1.13.1 the Copy tick followed the chime's switch.
        playCopySound = try values.decodeIfPresent(Bool.self, forKey: .playCopySound) ?? playSound
        playSaveSound = try values.decodeIfPresent(Bool.self, forKey: .playSaveSound) ?? true
        playDiscardSound = try values.decodeIfPresent(Bool.self, forKey: .playDiscardSound) ?? true
        recentAreas = try values.decodeIfPresent(Int.self, forKey: .recentAreas) ?? Self.defaultRecentAreas
        timerSeconds = try values.decodeIfPresent(Int.self, forKey: .timerSeconds) ?? Self.defaultTimerSeconds
    }
}

/// An area shot before, for the picker's L key: where it was, in global
/// AppKit points, and on which display.
struct ScreenshotRecentArea: Codable, Equatable {
    var x: Double
    var y: Double
    var width: Double
    var height: Double
    var displayID: UInt32

    init(rect: CGRect, displayID: CGDirectDisplayID) {
        x = rect.minX; y = rect.minY; width = rect.width; height = rect.height
        self.displayID = displayID
    }

    var rect: CGRect { CGRect(x: x, y: y, width: width, height: height) }

    /// Saved on this Mac only: screen positions mean nothing on another one,
    /// so Import & Export leaves them out (`SettingsBackup.excludedKeys`).
    static let defaultsKey = "screenshotRecentAreas"

    /// `list` with `area` first, the same area not twice, at most `limit` long.
    static func adding(_ area: ScreenshotRecentArea, to list: [ScreenshotRecentArea], limit: Int) -> [ScreenshotRecentArea] {
        guard limit > 0 else { return [] }
        return Array(([area] + list.filter { $0 != area }).prefix(limit))
    }

    static func load(_ defaults: UserDefaults = .standard) -> [ScreenshotRecentArea] {
        guard let data = defaults.data(forKey: defaultsKey) else { return [] }
        return (try? JSONDecoder().decode([ScreenshotRecentArea].self, from: data)) ?? []
    }

    static func save(_ list: [ScreenshotRecentArea], _ defaults: UserDefaults = .standard) {
        if list.isEmpty { defaults.removeObject(forKey: defaultsKey) }
        else if let data = try? JSONEncoder().encode(list) { defaults.set(data, forKey: defaultsKey) }
    }
}

/// Names, files and the clipboard for screenshots.
enum ScreenshotFiles {
    /// The Desktop, where shots go unless another folder is chosen.
    static var desktop: URL { FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0] }

    /// The folder a saved path names, or the Desktop for none.
    static func folder(_ path: String?) -> URL {
        guard let path, !path.isEmpty else { return desktop }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    /// A path as people read it: `~/Desktop` rather than `/Users/name/Desktop`.
    static func displayPath(_ url: URL) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let path = url.path
        return path == home ? "~" : path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
    }

    /// The name, without its extension, of a shot taken at `date` of `app`:
    /// `pattern` with {date}, {time} and {app} filled in, made safe for a file.
    /// A pattern that comes out empty gives the default name instead.
    static func baseName(_ pattern: String = ScreenshotOptions.defaultFileName, at date: Date, app: String? = nil) -> String {
        func formatted(_ format: String) -> String {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = format
            return formatter.string(from: date)
        }
        let appName = app.map(safe).flatMap { $0.isEmpty ? nil : $0 } ?? "Screen"
        let name = safe(pattern
            .replacingOccurrences(of: "{date}", with: formatted("yy.MM.dd"))
            .replacingOccurrences(of: "{time}", with: formatted("HH.mm.ss"))
            .replacingOccurrences(of: "{app}", with: appName))
        if name.isEmpty { return pattern == ScreenshotOptions.defaultFileName ? "Screenshot" : baseName(at: date, app: app) }
        return String(name.prefix(ScreenshotOptions.maximumFileNameLength))
    }

    /// Text that can stand in a file name: no `/` or `:` (Finder shows one as
    /// the other), no control characters, and no leading dot, which would hide the file.
    static func safe(_ text: String) -> String {
        let cleaned = String(String.UnicodeScalarView(text.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }))
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        var trimmed = cleaned.trimmingCharacters(in: .whitespaces)
        while trimmed.hasPrefix(".") { trimmed.removeFirst(); trimmed = trimmed.trimmingCharacters(in: .whitespaces) }
        return trimmed
    }

    /// A file in `folder` named `base`, then `base (2)`, `base (3)`… for the
    /// first name no file holds yet.
    static func freshURL(in folder: URL, base: String, fileExtension: String = "png") -> URL {
        var number = 1
        while true {
            let name = number == 1 ? base : "\(base) (\(number))"
            let url = folder.appendingPathComponent(name).appendingPathExtension(fileExtension)
            if !FileManager.default.fileExists(atPath: url.path) { return url }
            number += 1
        }
    }

    /// The shot as PNG, for the clipboard.
    static func png(_ shot: Screenshot) -> Data? { encode(shot, as: .png) }

    /// The shot in `format`, marked with its pixels per point (144 dpi on a
    /// Retina display) so Preview opens it at its size on screen. Nil when
    /// this Mac cannot write that format.
    static func encode(_ shot: Screenshot, as format: ScreenshotOptions.Format) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, format.type.identifier as CFString, 1, nil),
              let image = format.isOpaque ? opaque(shot.image) : shot.image else { return nil }
        let dpi = 72 * shot.scale
        var properties: [CFString: Any] = [kCGImagePropertyDPIWidth: dpi, kCGImagePropertyDPIHeight: dpi]
        if format.isLossy { properties[kCGImageDestinationLossyCompressionQuality] = ScreenshotOptions.compressionQuality }
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }

    /// The image drawn on white, for formats without see-through pixels:
    /// otherwise a window's transparent corners come out black.
    static func opaque(_ image: CGImage) -> CGImage? {
        switch image.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: return image
        default: break
        }
        let space = image.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(bounds)
        context.draw(image, in: bounds)
        return context.makeImage()
    }

    /// Writes the shot to a fresh file in `folder`, making the folder if it is
    /// missing. A format this Mac cannot write falls back to PNG.
    static func save(_ shot: Screenshot, in folder: URL, base: String, format: ScreenshotOptions.Format = .png) throws -> URL {
        var used = format
        var data = encode(shot, as: format)
        if data == nil, format != .png {
            DebugLog.shared.log("screenshots", "Could not write \(format.rawValue); saved as PNG instead")
            used = .png
            data = encode(shot, as: .png)
        }
        guard let data else { throw ScreenshotError.message("The screenshot could not be encoded as \(used.rawValue.uppercased()).") }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = freshURL(in: folder, base: base, fileExtension: used.fileExtension)
        try data.write(to: url, options: .withoutOverwriting)
        return url
    }

    /// Puts the image on the clipboard, and the file with it when there is
    /// one, so a paste into a chat gets the picture and a paste into Finder
    /// the file. Returns the clipboard's change count after writing, so a
    /// later change can tell whether the clipboard still holds this shot.
    @discardableResult
    static func copy(_ shot: Screenshot, file: URL?) -> Int {
        // One item with every type, so an app picks the one it reads best.
        let item = NSPasteboardItem()
        if let data = png(shot) { item.setData(data, forType: .png) }
        if let tiff = NSImage(cgImage: shot.image, size: shot.pointSize).tiffRepresentation { item.setData(tiff, forType: .tiff) }
        if let file { item.setString(file.absoluteString, forType: .fileURL) }
        let board = NSPasteboard.general
        board.clearContents()
        board.writeObjects([item])
        return board.changeCount
    }
}

enum ScreenshotError: LocalizedError {
    case message(String)
    var errorDescription: String? { if case .message(let text) = self { text } else { nil } }
}
