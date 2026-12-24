#if SELFTEST
import AppKit
import ImageIO

/// Screenshots without the screen: the saved options, file names, formats
/// and where the card sits. Nothing here captures the screen, opens a panel
/// or touches the Trash.
@MainActor
enum ScreenshotSelfTest {
    static func run() -> [String] {
        var failures: [String] = []
        func expect(_ condition: @autoclosure () -> Bool, _ message: String) { if !condition() { failures.append("Screenshots: " + message) } }

        // Options: defaults, older values, and what is refused.
        let empty = try? JSONDecoder().decode(ScreenshotOptions.self, from: Data("{}".utf8))
        expect(empty == ScreenshotOptions(), "an empty saved value loads as the defaults")
        let older = try? JSONDecoder().decode(ScreenshotOptions.self, from: Data(#"{"format":"jpeg"}"#.utf8))
        expect(older?.format == .jpeg && older?.cardSide == .right && older?.cardSeconds == 6, "a value missing fields keeps what it has and defaults the rest")
        var options = ScreenshotOptions()
        expect(options.isValid && options.closeAction == .keep && options.cardSize == .medium && options.format == .png, "the defaults are valid")
        expect(options.saveWhen == .later && !options.saveAfterCopy && options.copyEachShot,
               "a shot waits to be saved, Copy alone doesn't save, and each shot is copied, to start with")
        expect(empty?.saveWhen == .later && older?.copyEachShot == true, "options saved before 1.12 load with the new defaults")

        // The arrow: one closed shape from the press to the release, with a head wider than its tail.
        if let arrow = ScreenshotMarkRenderer.arrowPath(from: CGPoint(x: 0, y: 0), to: CGPoint(x: 200, y: 0), scale: 2) {
            let box = arrow.boundingBoxOfPath
            expect(abs(box.minX) < 0.01 && box.maxX <= 200 && box.maxX > 197, "the arrow runs from the press to just short of the release")
            expect(box.height > 30 && abs(box.midY) < 0.01, "the arrow's head is broad and centred on its line")
            expect(arrow.contains(CGPoint(x: 190, y: 0)) && !arrow.contains(CGPoint(x: 10, y: 5)), "the head is filled and the tail is thin")
        } else {
            expect(false, "an arrow with a length has a shape")
        }
        expect(ScreenshotMarkRenderer.arrowPath(from: .zero, to: .zero, scale: 2) == nil, "an arrow of no length has no shape")
        if let short = ScreenshotMarkRenderer.arrowPath(from: .zero, to: CGPoint(x: 20, y: 0), scale: 2) {
            expect(short.boundingBoxOfPath.height < 20, "a short arrow gets a smaller head")
        }
        options.cardSeconds = 0
        expect(options.isValid, "0 seconds (until closed) is valid")
        options.cardSeconds = -1
        expect(!options.isValid, "a negative time is refused")
        options.cardSeconds = 601
        expect(!options.isValid, "more than 10 minutes is refused")
        options = ScreenshotOptions()
        options.fileName = String(repeating: "a", count: 201)
        expect(!options.isValid, "a name longer than 200 characters is refused")
        options.fileName = "line\nbreak"
        expect(!options.isValid, "a name with a control character is refused")
        func decodes(_ value: [String: Any]) -> Bool {
            (try? BridgeRequest.decode(type: "settings.set", payload: ["key": "screenshotOptions", "value": value])) != nil
        }
        expect(decodes(["cardSide": "left"]), "the bridge accepts a partial options value")
        expect(!decodes(["cardSeconds": 9999]), "the bridge refuses a time out of range")
        expect(!decodes(["format": "gif"]), "the bridge refuses an unknown format")
        expect(!decodes(["closeAction": "shred"]), "the bridge refuses an unknown ✕ action")
        let saved = try? JSONEncoder().encode(ScreenshotOptions())
        expect(saved.map { SettingsBackup.accepts("screenshotOptions", $0) } == true, "Import accepts saved options")
        expect(!SettingsBackup.accepts("screenshotOptions", Data(#"{"cardSeconds":-5}"#.utf8)), "Import refuses invalid options")

        // File names.
        let date = Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 8, hour: 3, minute: 1, second: 4))!
        expect(ScreenshotFiles.baseName(at: date) == "ArfanMenu3-Screenshot-26.11.08 at 03.01.04", "the default name is ArfanMenu3-Screenshot-26.11.08 at 03.01.04")
        expect(ScreenshotFiles.baseName("{app} {date} {time}", at: date, app: "Safari") == "Safari 26.11.08 03.01.04", "{app}, {date} and {time} are filled in")
        expect(ScreenshotFiles.baseName("{app}", at: date, app: nil) == "Screen", "{app} without an app is Screen")
        expect(ScreenshotFiles.baseName("{app}", at: date, app: "A/B: C") == "A-B- C", "an app name loses / and :")
        expect(ScreenshotFiles.baseName("a/b:c", at: date) == "a-b-c", "/ and : become -")
        expect(ScreenshotFiles.baseName("  ..hidden", at: date) == "hidden", "a name never starts with a dot")
        expect(ScreenshotFiles.baseName("", at: date) == ScreenshotFiles.baseName(at: date), "an empty pattern gives the default name")
        expect(ScreenshotFiles.baseName(String(repeating: "{app}", count: 40), at: date, app: "Preview").count == 200, "a long name is cut to 200 characters")

        // Formats: each one writes, as itself, and JPEG puts see-through pixels on white.
        // Large enough for the HEIC encoder, which refuses very small images on some Macs.
        let width = 128, height = 64
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        // sRGB blue: `CGColor(red:green:blue:alpha:)` is Generic RGB, which lands as (4, 51, 255).
        context.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1))
        context.fill(CGRect(x: width / 2, y: 0, width: width / 2, height: height))
        let image = context.makeImage()!
        let shot = Screenshot(image: image, scale: 2)
        for format in ScreenshotOptions.Format.allCases {
            let data = ScreenshotFiles.encode(shot, as: format)
            let type = data.flatMap { CGImageSourceCreateWithData($0 as CFData, nil) }.flatMap(CGImageSourceGetType) as String?
            expect(type == format.type.identifier, "\(format.rawValue) writes a \(format.rawValue) file")
        }
        if let flat = ScreenshotFiles.opaque(image) {
            var pixels = [UInt8](repeating: 0, count: width * height * 4)
            let reader = CGContext(data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                                   bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            reader.draw(flat, in: CGRect(x: 0, y: 0, width: width, height: height))
            expect(pixels[0] == 255 && pixels[1] == 255 && pixels[2] == 255, "see-through pixels become white for JPEG and HEIC")
            expect(pixels[(width - 1) * 4 + 2] == 255 && pixels[(width - 1) * 4] == 0, "solid pixels keep their colour")
        } else { expect(false, "an image with see-through pixels can be flattened") }

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("screenshots-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = try? ScreenshotFiles.save(shot, in: folder, base: "Shot", format: .jpeg)
        let second = try? ScreenshotFiles.save(shot, in: folder, base: "Shot", format: .jpeg)
        expect(first?.lastPathComponent == "Shot.jpg", "a JPEG is saved as .jpg, making the folder")
        expect(second?.lastPathComponent == "Shot (2).jpg", "a name already taken gets (2)")

        // The chime: built, not played. It starts and ends on silence and never clips.
        expect(ScreenshotOptions().playSound && empty?.playSound == true, "the chime is on by default, also for a value saved before it existed")
        let chime = ScreenshotSound.samples()
        expect(chime.count == Int(ScreenshotSound.length * ScreenshotSound.sampleRate), "the chime lasts its length")
        expect(abs((chime.map(abs).max() ?? 0) - 0.8) < 0.001, "the chime peaks at 80% of full scale")
        expect(abs(chime.first ?? 1) < 0.01 && abs(chime.last ?? 1) < 0.01, "the chime starts and ends on silence")
        let wav = ScreenshotSound.wav()
        expect(wav.prefix(4) == Data("RIFF".utf8) && wav.subdata(in: 8..<12) == Data("WAVE".utf8) && wav.count == 44 + chime.count * 2,
               "the chime is a 16-bit mono WAV")
        expect(NSSound(data: wav) != nil, "NSSound reads the chime")
        let tick = ScreenshotSound.copySamples()
        expect(tick.count == Int(ScreenshotSound.copyLength * ScreenshotSound.sampleRate) && tick.count < chime.count, "the Copy tick is shorter than the chime")
        expect(abs(tick.first ?? 1) < 0.01 && abs(tick.last ?? 1) < 0.01 && ScreenshotSound.copyVolume < ScreenshotSound.volume,
               "the Copy tick starts and ends on silence and is quieter than the chime")
        expect(NSSound(data: ScreenshotSound.wav(tick)) != nil, "NSSound reads the Copy tick")
        for kind in ScreenshotSound.Kind.allCases {
            let samples = ScreenshotSound.samples(kind)
            expect(!samples.isEmpty && abs(samples.first ?? 1) < 0.01 && abs(samples.last ?? 1) < 0.01 && ScreenshotSound.volume(kind) <= ScreenshotSound.volume,
                   "the \(kind.rawValue) sound starts and ends on silence and is no louder than the chime")
            expect(NSSound(data: ScreenshotSound.wav(samples)) != nil, "NSSound reads the \(kind.rawValue) sound")
            expect((try? BridgeRequest.decode(type: "screenshots.playSound", payload: ["sound": kind.rawValue])) != nil, "Play asks for the \(kind.rawValue) sound")
        }
        expect((try? BridgeRequest.decode(type: "screenshots.playSound", payload: nil)) == .screenshotsPlaySound(.shot), "Play with nothing named plays the chime")
        expect((try? BridgeRequest.decode(type: "screenshots.playSound", payload: ["sound": "boom"])) == nil, "an unknown sound is refused")
        let fresh = ScreenshotOptions()
        expect(fresh.plays(.copy) && fresh.plays(.save) && fresh.plays(.discard), "every sound is on to start with")
        let quiet = try? JSONDecoder().decode(ScreenshotOptions.self, from: Data(#"{"playSound":false}"#.utf8))
        expect(quiet?.plays(.copy) == false && quiet?.plays(.save) == true, "with the chime off before 1.13.1, the Copy tick stays off too")

        // The card: its size and where it rests and slides from.
        let visible = NSRect(x: 0, y: 25, width: 1440, height: 850)
        let small = ScreenshotThumbnail.size(for: NSSize(width: 1512, height: 982), limit: ScreenshotOptions.CardSize.small.maximum)
        expect(small.width <= 160 && small.height <= 110 && abs(small.width / small.height - 1512 / 982) < 0.02, "a small card keeps the shot's shape within 160 × 110")
        let large = ScreenshotThumbnail.size(for: NSSize(width: 1512, height: 982), limit: ScreenshotOptions.CardSize.large.maximum)
        expect(large.width > small.width && large.width <= 320, "a large card is larger, within 320 points")
        expect(ScreenshotThumbnail.size(for: NSSize(width: 100, height: 80), limit: ScreenshotOptions.CardSize.large.maximum) == NSSize(width: 100, height: 80),
               "a shot smaller than the card stays its own size")
        expect(ScreenshotThumbnail.size(for: NSSize(width: 10, height: 10), limit: ScreenshotOptions.CardSize.small.maximum) == NSSize(width: 60, height: 44),
               "a tiny shot still gets a card big enough to click")
        let size = NSSize(width: 220, height: 150)
        let left = ScreenshotThumbnail.frames(size: size, in: visible, side: .left)
        expect(left.resting.minX == visible.minX + 20 && left.resting.minY == visible.minY + 20, "the left card rests 20 points in from the bottom-left corner")
        expect(left.hidden.maxX < visible.minX, "the left card slides in from past the left edge")
        let right = ScreenshotThumbnail.frames(size: size, in: visible, side: .right)
        expect(right.resting.maxX == visible.maxX - 20 && right.resting.minY == visible.minY + 20, "the right card rests 20 points in from the bottom-right corner")
        expect(right.hidden.minX > visible.maxX, "the right card slides in from past the right edge")
        return failures
    }
}
#endif
