#if SELFTEST
import CoreGraphics
import Foundation

/// Scrolling capture without the screen: made-up pages are cut into pieces
/// the way scrolling would show them, and the stitched picture must equal the
/// page. Nothing here captures the screen or opens a panel.
@MainActor
enum ScrollingCaptureSelfTest {
    static func run() -> [String] {
        var failures: [String] = []
        func expect(_ condition: @autoclosure () -> Bool, _ message: String) { if !condition() { failures.append("Scrolling capture: " + message) } }

        let width = 48, frame = 120, header = 14, footer = 10
        let window = frame - header - footer

        /// One row of the made-up page: a pattern of its own, except every
        /// seventh row, which is blank like the gaps between paragraphs.
        func contentRow(_ y: Int) -> [UInt8] {
            if y % 7 == 3 { return [UInt8](repeating: 255, count: width * 4) }
            return (0..<width).flatMap { x -> [UInt8] in
                let value = UInt32(truncatingIfNeeded: (y &* 2_654_435_761) ^ (x &* 40_503))
                return [UInt8(value & 0xff), UInt8((value >> 8) & 0xff), UInt8((value >> 16) & 0xff), 255]
            }
        }
        func solid(_ shade: UInt8, rows: Int) -> [UInt8] {
            (0..<(rows * width)).flatMap { x -> [UInt8] in [shade, UInt8(x / width % 2 == 0 ? 30 : 31), shade, 255] }
        }
        let headerRows = solid(20, rows: header), footerRows = solid(200, rows: footer)
        /// What the screen shows with the page scrolled to `y`: a sticky
        /// header, the page from `y`, and a sticky footer.
        func piece(_ y: Int) -> [UInt8] { headerRows + (y..<(y + window)).flatMap(contentRow) + footerRows }
        func page(through y: Int) -> [UInt8] { headerRows + (0..<(y + window)).flatMap(contentRow) + footerRows }

        var stitcher = ScrollingStitcher(first: piece(0), width: width, height: frame, maximumHeight: 4000)
        expect(stitcher.add(pixels: piece(0)) == .unchanged, "a piece that did not move adds nothing")
        expect(stitcher.add(pixels: piece(30)) == .added(rows: 30), "a scroll of 30 rows adds 30 rows")
        expect(stitcher.add(pixels: piece(31)) == .added(rows: 1), "a scroll of one row adds one row")
        expect(stitcher.add(pixels: piece(10)) == .lost, "scrolling back up is ignored")
        expect(stitcher.add(pixels: piece(31 + window)) == .lost, "a jump with no overlap is ignored")
        expect(stitcher.add(pixels: piece(80)) == .added(rows: 49), "after a lost piece, the next one lines up with the last one used")
        expect(stitcher.add(pixels: piece(150)) == .added(rows: 70), "a big scroll that still overlaps is added")
        expect(stitcher.height == frame + 150, "the picture is the first piece plus every scrolled row")
        expect(stitcher.pixels == page(through: 150), "the stitched picture equals the page, header once at the top and footer once at the bottom")
        expect(stitcher.pieces == 5, "it counts the pieces it used")
        expect(stitcher.image()?.height == frame + 150, "the picture comes out as an image of the right height")
        expect(stitcher.tail(rows: 40)?.height == 40, "the live preview is the bottom rows")

        // A page that only scrolls, with no sticky parts.
        var plain = ScrollingStitcher(first: (0..<frame).flatMap(contentRow), width: width, height: frame, maximumHeight: 4000)
        expect(plain.add(pixels: (45..<(45 + frame)).flatMap(contentRow)) == .added(rows: 45), "a page with no sticky parts lines up")
        expect(plain.pixels == (0..<(45 + frame)).flatMap(contentRow), "and joins without a seam")

        // An overlay scroll bar fading in at the right edge does not spoil the match.
        func withBar(_ pixels: [UInt8]) -> [UInt8] {
            var copy = pixels
            for y in 0..<frame { for x in (width - 3)..<width { copy[(y * width + x) * 4] = 128 } }
            return copy
        }
        var barred = ScrollingStitcher(first: piece(0), width: width, height: frame, maximumHeight: 4000, ignoredRightColumns: 4)
        expect(barred.add(pixels: withBar(piece(25))) == .added(rows: 25), "the right edge is left out of the comparison")

        // The height limit.
        var capped = ScrollingStitcher(first: piece(0), width: width, height: frame, maximumHeight: frame + 40)
        expect(capped.add(pixels: piece(30)) == .added(rows: 30), "pieces are added up to the limit")
        expect(capped.add(pixels: piece(60)) == .full, "a piece past the limit is refused")
        expect(capped.isFull && capped.height == frame + 30, "and the picture stays as it was")

        // Where the overlap is all one solid block, every shift looks right:
        // skip the piece rather than guess (a real web page did this).
        func blockRow(_ y: Int) -> [UInt8] { (50..<130).contains(y) ? (0..<width).flatMap { x in [UInt8(x * 5), 90, 160, 255] } : contentRow(y) }
        var blocky = ScrollingStitcher(first: (0..<frame).flatMap(blockRow), width: width, height: frame, maximumHeight: 4000)
        expect(blocky.add(pixels: (100..<(100 + frame)).flatMap(blockRow)) == .lost, "an overlap inside a solid block is skipped, not guessed")
        expect(blocky.add(pixels: (40..<(40 + frame)).flatMap(blockRow)) == .added(rows: 40), "an overlap that includes the block's edge lines up exactly")

        // Text moving over a still, dim picture, like ArfanTerminal1 over its
        // background, with a blinking cursor: no row ever matches exactly.
        func backdrop(_ screenRow: Int, _ x: Int) -> UInt8 { UInt8(40 + (x * 7 + screenRow * 13) % 16) }
        func lit(_ line: Int, _ x: Int) -> Bool {
            line % 4 != 3 && (UInt32(truncatingIfNeeded: (line &* 2_654_435_761) ^ (x &* 40_503)) >> 7) % 4 == 0
        }
        func terminal(_ y: Int, cursor: Bool = false) -> [UInt8] {
            (0..<frame).flatMap { row in (0..<width).flatMap { x -> [UInt8] in
                let value: UInt8 = cursor && row >= 100 && row < 108 && x < 4 ? 250 : lit(y + row, x) ? 230 : backdrop(row, x)
                return [value, value, value, 255]
            } }
        }
        var term = ScrollingStitcher(first: terminal(0), width: width, height: frame, maximumHeight: 4000)
        expect(term.add(pixels: terminal(0, cursor: true)) == .unchanged, "a blinking cursor alone is not a scroll")
        expect(term.add(pixels: terminal(20)) == .added(rows: 20), "text moving over a still picture lines up")
        expect(term.add(pixels: terminal(37, cursor: true)) == .added(rows: 17), "and keeps lining up with the cursor on")
        expect(term.height == frame + 37, "the terminal picture grows by what scrolled")

        // A blank page has nothing to line up.
        let blank = [UInt8](repeating: 255, count: width * frame * 4)
        var empty = ScrollingStitcher(first: blank, width: width, height: frame, maximumHeight: 4000)
        expect(empty.add(pixels: blank) == .unchanged, "a blank page is unchanged")

        // A piece of another size is refused.
        expect(plain.add(pixels: [UInt8](repeating: 0, count: 16)) == .wrongSize, "a piece of another size is refused")

        // Images in and out keep every pixel.
        if let image = ScrollingStitcher.image(piece(0), width: width, height: frame, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!),
           let back = ScrollingStitcher.rgba(image, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!) {
            expect(back == piece(0), "a piece read from an image keeps every pixel")
        } else {
            expect(false, "a piece can be made into an image and read back")
        }

        // The picker's help card.
        let areaKeys = PickerHint.for(.area).keys.map(\.key)
        expect(["Space", "S", "L", "P", "T", "Esc"].allSatisfy(areaKeys.contains), "the area card names Space, S, L, P, T and Escape")
        for mode in [ScreenshotPicker.Mode.area, .window, .scroll] {
            let hint = PickerHint.for(mode)
            expect(!hint.title.isEmpty && hint.keys.allSatisfy { !$0.action.isEmpty } && hint.keys.contains { $0.key == "Esc" }, "every card has words and Escape")
        }
        expect(PickerHint.for(.scroll).accent && PickerHint.for(.scroll).detail != nil, "scrolling capture's card is orange and says what comes next")
        expect(PickerHint.make(mode: .area, chosen: true).keys.contains { $0.key == "S" }, "a chosen area can be turned into a scrolling capture")
        expect(PickerHint.make(mode: .area, precise: true, timerSeconds: 5).status == "Precise: adjust before shooting  ·  Timer: 5 s", "P and T show in the card")
        expect(PickerHint.make(mode: .scroll, timerSeconds: 5).status == nil, "the timer does not apply to scrolling capture")
        expect(PickerHint.make(mode: .area, note: "No last area yet").note == "No last area yet", "a note shows once")

        // P's handles: grabbing, moving and resizing a chosen area.
        let box = CGRect(x: 100, y: 100, width: 200, height: 100), screenFrame = CGRect(x: 0, y: 0, width: 1000, height: 800)
        expect(PickerGeometry.handle(at: CGPoint(x: 200, y: 150), in: box) == .move, "inside the area moves it")
        expect(PickerGeometry.handle(at: CGPoint(x: 101, y: 150), in: box) == .left, "its left edge resizes it")
        expect(PickerGeometry.handle(at: CGPoint(x: 300, y: 200), in: box) == .topRight, "its top right corner resizes both ways")
        expect(PickerGeometry.handle(at: CGPoint(x: 200, y: 96), in: box) == .bottom, "just outside an edge still grabs it")
        expect(PickerGeometry.handle(at: CGPoint(x: 500, y: 500), in: box) == nil, "far away grabs nothing")
        expect(PickerGeometry.apply(.right, to: box, dx: 50, dy: 0, within: screenFrame, minimum: 8) == CGRect(x: 100, y: 100, width: 250, height: 100),
               "dragging the right edge widens it")
        expect(PickerGeometry.apply(.top, to: box, dx: 0, dy: -500, within: screenFrame, minimum: 8).height == 8, "it never shrinks below the minimum")
        expect(PickerGeometry.apply(.move, to: box, dx: 2000, dy: 0, within: screenFrame, minimum: 8).maxX == 1000, "moving stops at the display's edge")
        expect(PickerGeometry.apply(.bottomLeft, to: box, dx: -10, dy: -10, within: screenFrame, minimum: 8) == CGRect(x: 90, y: 90, width: 210, height: 110),
               "a corner moves two edges")
        let done = PickerGeometry.doneButton(for: box, size: PickerGeometry.doneSize, in: screenFrame)
        expect(done.maxY <= box.minY && done.maxX == box.maxX, "Done sits under the area's right end")
        expect(PickerGeometry.doneButton(for: CGRect(x: 0, y: 0, width: 400, height: 300), size: PickerGeometry.doneSize, in: screenFrame).minY >= 0,
               "and inside it when there is no room below")

        // L's last areas.
        let first = ScreenshotRecentArea(rect: CGRect(x: 1, y: 2, width: 30, height: 40), displayID: 7)
        let second = ScreenshotRecentArea(rect: CGRect(x: 5, y: 6, width: 70, height: 80), displayID: 7)
        let third = ScreenshotRecentArea(rect: CGRect(x: 9, y: 9, width: 99, height: 99), displayID: 8)
        var recent = ScreenshotRecentArea.adding(first, to: [], limit: 3)
        recent = ScreenshotRecentArea.adding(second, to: recent, limit: 3)
        recent = ScreenshotRecentArea.adding(first, to: recent, limit: 3)
        expect(recent == [first, second], "the newest area comes first and an area is kept once")
        recent = ScreenshotRecentArea.adding(third, to: recent, limit: 2)
        expect(recent == [third, first], "only as many as Settings keeps")
        expect(ScreenshotRecentArea.adding(third, to: recent, limit: 0).isEmpty, "0 keeps none")
        let suite = "ArfanMenu3RecentAreasSelfTest.\(UUID().uuidString)"
        if let defaults = UserDefaults(suiteName: suite) {
            ScreenshotRecentArea.save(recent, defaults)
            expect(ScreenshotRecentArea.load(defaults) == recent, "last areas survive a restart")
            ScreenshotRecentArea.save([], defaults)
            expect(defaults.data(forKey: ScreenshotRecentArea.defaultsKey) == nil, "an empty list leaves nothing behind")
            defaults.removePersistentDomain(forName: suite)
        }
        expect(SettingsBackup.excludedKeys.contains(ScreenshotRecentArea.defaultsKey), "Import & Export leaves the last areas out")

        // Their settings.
        let older = try? JSONDecoder().decode(ScreenshotOptions.self, from: Data(#"{"cardSeconds":3}"#.utf8))
        expect(older?.recentAreas == 3 && older?.timerSeconds == 5, "options saved before 1.10 get 3 last areas and a 5-second timer")
        var options = ScreenshotOptions()
        options.recentAreas = 0
        expect(options.isValid, "0 last areas is allowed (off)")
        options.recentAreas = 11
        expect(!options.isValid, "more than 10 last areas is refused")
        options = ScreenshotOptions()
        options.timerSeconds = 0
        expect(!options.isValid, "a 0-second timer is refused")
        options.timerSeconds = 60
        expect(options.isValid, "a 60-second timer is allowed")
        func decodes(_ value: [String: Any]) -> Bool {
            (try? BridgeRequest.decode(type: "settings.set", payload: ["key": "screenshotOptions", "value": value])) != nil
        }
        expect(decodes(["recentAreas": 5, "timerSeconds": 10]), "the bridge accepts the new settings")
        expect(!decodes(["timerSeconds": 99]), "the bridge refuses a timer out of range")

        // The picker's scrolling mode.
        expect(ScreenshotPicker.scrollingMinimumSize == CGSize(width: 40, height: 40), "a scrolling area must be at least 40 × 40 points")
        expect(ScrollingCapture.barFrame(for: CGRect(x: 100, y: 400, width: 600, height: 300), size: CGSize(width: 420, height: 40),
                                         in: CGRect(x: 0, y: 0, width: 1440, height: 900)).maxY <= 400,
               "the bar sits below the area when there is room")
        expect(ScrollingCapture.barFrame(for: CGRect(x: 100, y: 10, width: 600, height: 880), size: CGSize(width: 420, height: 40),
                                         in: CGRect(x: 0, y: 0, width: 1440, height: 900)).minY >= 10,
               "the bar sits inside the area's bottom when the area fills the screen")
        return failures
    }
}
#endif
