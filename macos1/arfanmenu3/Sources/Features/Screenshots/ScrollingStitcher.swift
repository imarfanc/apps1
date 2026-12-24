import CoreGraphics
import Foundation

/// Joins the pieces of a scrolling capture into one tall picture.
///
/// Every piece is the same area of the screen, shot again after the content
/// under it scrolled. Each new piece is lined up against the one before, and
/// only the rows below what they share are added. Rows that stay put at the
/// top or bottom (a sticky header, a toolbar, a footer) are kept once at the
/// top and moved down to stay at the bottom.
///
/// Lining up compares an outline of each piece rather than its exact pixels,
/// an idea taken from ScrollSnap (github.com/Brkgng/ScrollSnap, MIT) and
/// written afresh here. Each row becomes 96 numbers saying how strong the
/// edges are across it: text and shapes have strong edges, while flat colour
/// and a dim picture behind a terminal have weak ones, so a still background
/// under moving text mostly drops out. Rows are compared with a tolerance,
/// the worst quarter of each row and the worst third of the rows are left out
/// (a blinking cursor, a still sidebar, a pinned bar), and rows that are flat
/// or repeat the row above (blank space, the inside of a solid block) are
/// skipped because they would match anywhere.
///
/// Pure pixels in and out, so the self-test can feed it made-up pieces.
struct ScrollingStitcher {
    // ─── Tuning ───────────────────────────────────────────────────────────────
    //
    // A pixel counts as an edge when it differs from its left or upper
    // neighbour by at least this much grey (0–255).
    static let edgeThreshold = 24
    // How many numbers describe one row's edges, and in how many blocks; the
    // worst `droppedBlocks` blocks of each row are left out of a comparison.
    static let bins = 96
    static let blocks = 8
    static let droppedBlocks = 2
    // A row whose strongest bin is below this has nothing on it.
    static let flatLevel: UInt8 = 6
    // Pieces line up when their rows differ by at most this much on average,
    // or by at most `looseError` when that is at most half as much as any
    // other line-up (a terminal over a picture never matches closely).
    static let closeError = 6.0
    static let looseError = 16.0
    // A bin that differs by more than this is a real difference (another
    // letter or digit), not noise from a picture behind the text.
    static let mismatchLevel = 20
    // At least this many rows with something on them must take part.
    static let minimumRows = 6
    // The furthest a piece may have moved, as a share of the area's height.
    static let maximumShift = 0.85

    /// What adding one piece did.
    enum Step: Equatable {
        /// The content moved down this many rows (pixels), now part of the picture.
        case added(rows: Int)
        /// Nothing under the area moved.
        case unchanged
        /// No line-up found: scrolled too far between pieces, scrolled up, or
        /// the content changed. The piece is ignored; the next one is compared
        /// with the last piece that was used.
        case lost
        /// The picture reached `maximumHeight`; nothing more is added.
        case full
        /// The piece is not the size of the first one.
        case wrongSize
    }

    let width: Int
    let frameHeight: Int
    /// The tallest the picture may get, in pixels.
    let maximumHeight: Int
    /// Columns at the right edge left out of the comparison, where an overlay
    /// scroll bar fades in and out while scrolling.
    let ignoredRightColumns: Int
    let colorSpace: CGColorSpace

    /// The picture so far: RGBA rows, top to bottom.
    private(set) var pixels: [UInt8]
    private(set) var height: Int
    /// How many pieces went into the picture.
    private(set) var pieces = 1
    private(set) var isFull = false
    private var previous: Outline

    private var rowBytes: Int { width * 4 }

    init(first: [UInt8], width: Int, height: Int, maximumHeight: Int, ignoredRightColumns: Int = 0,
         colorSpace: CGColorSpace = CGColorSpace(name: CGColorSpace.sRGB)!) {
        precondition(first.count == width * height * 4, "a piece is width × height RGBA pixels")
        self.width = width
        self.frameHeight = height
        self.maximumHeight = max(height, maximumHeight)
        self.ignoredRightColumns = min(max(0, ignoredRightColumns), width - 1)
        self.colorSpace = colorSpace
        pixels = first
        self.height = height
        previous = Outline(first, width: width, height: height, compareWidth: width - self.ignoredRightColumns)
    }

    init?(first image: CGImage, maximumHeight: Int, ignoredRightColumns: Int = 0) {
        let space = Self.space(for: image)
        guard let pixels = Self.rgba(image, colorSpace: space) else { return nil }
        self.init(first: pixels, width: image.width, height: image.height, maximumHeight: maximumHeight,
                  ignoredRightColumns: ignoredRightColumns, colorSpace: space)
    }

    // MARK: Adding pieces

    mutating func add(_ image: CGImage) -> Step {
        guard image.width == width, image.height == frameHeight else { return .wrongSize }
        guard let next = Self.rgba(image, colorSpace: colorSpace) else { return .wrongSize }
        return add(pixels: next)
    }

    mutating func add(pixels next: [UInt8]) -> Step {
        guard next.count == width * frameHeight * 4 else { return .wrongSize }
        if isFull { return .full }
        let outline = Outline(next, width: width, height: frameHeight, compareWidth: width - ignoredRightColumns)
        let count = frameHeight

        // Rows that did not move at all, from the top and from the bottom.
        // These are compared pixel for pixel: the joining below is exact only
        // when everything between them moved.
        var top = 0
        while top < count, outline.hashes[top] == previous.hashes[top] { top += 1 }
        var bottom = 0
        while bottom < count - top, outline.hashes[count - 1 - bottom] == previous.hashes[count - 1 - bottom] { bottom += 1 }
        // Only a sliver changed (a blinking cursor, a clock): nothing scrolled.
        if count - top - bottom < Self.minimumRows * 2 { return .unchanged }

        guard let moved = Self.shift(outline, previous, from: top, to: count - bottom) else { return .lost }
        if moved == 0 { return .unchanged }
        if height + moved > maximumHeight {
            isFull = true
            return .full
        }

        // The picture ends with the last piece's bottom rows. Take off its
        // unmoving bottom band, add the rows that scrolled into view, then put
        // this piece's bottom band back.
        pixels.removeLast(bottom * rowBytes)
        pixels.append(contentsOf: next[((count - bottom - moved) * rowBytes)..<(count * rowBytes)])
        height += moved
        pieces += 1
        previous = outline
        return .added(rows: moved)
    }

    /// How far the content between rows `from` and `to` moved up (0 when it
    /// did not), or nil when no shift lines up well enough or it moved down.
    /// Both directions are tried, so a small scroll up is seen as one instead
    /// of being matched to some similar-looking row further down.
    static func shift(_ current: Outline, _ previous: Outline, from: Int, to: Int) -> Int? {
        let middle = to - from
        guard middle >= minimumRows * 2 else { return nil }
        let furthest = Int(Double(middle) * maximumShift)

        // Rows of the new piece, at `shift`, that fall inside the old piece's middle.
        func overlap(_ shift: Int) -> Range<Int> { max(from, from - shift)..<min(to, to - shift) }
        // A quick pass over every shift, on every fourth row: the share of
        // bins that differ for real, then the average difference…
        var rough: [(shift: Int, error: Double)] = []
        for shift in -furthest...furthest {
            var mismatched = 0, sum = 0.0, compared = 0
            for row in stride(from: overlap(shift).lowerBound, to: overlap(shift).upperBound, by: 4)
            where !(current.plain[row] && previous.plain[row + shift]) {
                mismatched += current.mismatches(row, previous, row + shift)
                sum += current.roughError(row, previous, row + shift)
                compared += 1
            }
            if compared >= 2 { rough.append((shift, Double(mismatched) / Double(compared * current.bins) * 1000 + sum / Double(compared))) }
        }
        // …then the closest dozen, and their neighbours, on every row. The line-up is
        // picked on every block of every row, so small differences such as the
        // numbers on otherwise identical terminal lines decide it; whether it is
        // good enough is judged leaving out the worst parts, which a cursor, a
        // still sidebar or a picture behind the text spoil.
        var shortlist: [Int] = []
        for candidate in rough.sorted(by: { $0.error < $1.error }) where shortlist.count < 12 {
            if !shortlist.contains(where: { abs($0 - candidate.shift) < 3 }) { shortlist.append(candidate.shift) }
        }
        // `exact` is the share of bins that differ for real, so noise spread
        // thinly everywhere counts for nothing and one wrong digit counts.
        var scored: [(shift: Int, exact: Double, tolerant: Double)] = []
        var errors: [Double] = []
        for candidate in shortlist {
            for shift in max(-furthest, candidate - 2)...min(furthest, candidate + 2) where !scored.contains(where: { $0.shift == shift }) {
                errors.removeAll(keepingCapacity: true)
                var mismatched = 0
                for row in overlap(shift) where !(current.plain[row] && previous.plain[row + shift]) {
                    mismatched += current.mismatches(row, previous, row + shift)
                    errors.append(current.error(row, previous, row + shift, tolerant: true))
                }
                guard errors.count >= minimumRows else { continue }
                // The worst third of the rows is left out.
                errors.sort()
                let kept = errors.prefix(max(minimumRows, errors.count * 2 / 3))
                scored.append((shift, Double(mismatched) / Double(errors.count * current.bins), kept.reduce(0, +) / Double(kept.count)))
            }
        }
        guard let best = scored.min(by: { ($0.exact, $0.tolerant, abs($0.shift)) < ($1.exact, $1.tolerant, abs($1.shift)) }),
              best.shift >= 0 else { return nil }
        if best.tolerant <= closeError { return best.shift }
        let runnerUp = scored.filter { abs($0.shift - best.shift) >= 4 }.map(\.exact).min()
        if best.tolerant <= looseError, runnerUp.map({ best.exact <= $0 / 2 }) ?? false { return best.shift }
        return nil
    }

    // MARK: Outlines

    /// A piece as rows of edge strengths, for lining pieces up.
    struct Outline {
        let rows: Int
        let bins: Int
        /// rows × bins edge strengths.
        var values: [UInt8]
        /// rows × blocks averages of `values`.
        var blockValues: [UInt8]
        /// Rows with nothing on them, or the same as the row above.
        var plain: [Bool]
        /// Each row's exact pixels as a hash, for rows that did not move.
        var hashes: [UInt64]
        /// The first bin of each block, and the end.
        let blockStarts: [Int]

        init(_ pixels: [UInt8], width: Int, height: Int, compareWidth: Int) {
            let columns = max(1, compareWidth)
            let bins = min(ScrollingStitcher.bins, columns)
            self.rows = height
            self.bins = bins
            let blocks = min(ScrollingStitcher.blocks, bins)
            blockStarts = (0...blocks).map { $0 * bins / blocks }
            var gray = [Int](repeating: 0, count: columns * height)
            var hashes = [UInt64](repeating: 0, count: height)
            pixels.withUnsafeBufferPointer { source in
                for y in 0..<height {
                    var hash: UInt64 = 0xcbf2_9ce4_8422_2325
                    for x in 0..<columns {
                        let pixel = (y * width + x) * 4
                        let (r, g, b) = (Int(source[pixel]), Int(source[pixel + 1]), Int(source[pixel + 2]))
                        gray[y * columns + x] = (r * 77 + g * 150 + b * 29) >> 8
                        hash = (hash ^ UInt64(r << 16 | g << 8 | b)) &* 0x0000_0100_0000_01B3
                    }
                    hashes[y] = hash
                }
            }
            self.hashes = hashes
            let binOf = (0..<columns).map { $0 * bins / columns }
            var binWidth = [Int](repeating: 0, count: bins)
            for bin in binOf { binWidth[bin] += 1 }
            var values = [UInt8](repeating: 0, count: height * bins)
            var sums = [Int](repeating: 0, count: bins)
            for y in 0..<height {
                for bin in 0..<bins { sums[bin] = 0 }
                let row = y * columns
                for x in 0..<columns {
                    let value = gray[row + x]
                    let across = x > 0 ? abs(value - gray[row + x - 1]) : 0
                    let down = y > 0 ? abs(value - gray[row - columns + x]) : 0
                    let edge = max(across, down)
                    if edge >= ScrollingStitcher.edgeThreshold { sums[binOf[x]] += edge }
                }
                for bin in 0..<bins { values[y * bins + bin] = UInt8(min(255, sums[bin] / binWidth[bin])) }
            }
            self.values = values
            var blockValues = [UInt8](repeating: 0, count: height * blocks)
            for y in 0..<height {
                for block in 0..<blocks {
                    let range = blockStarts[block]..<blockStarts[block + 1]
                    let total = range.reduce(0) { $0 + Int(values[y * bins + $1]) }
                    blockValues[y * blocks + block] = UInt8(total / max(1, range.count))
                }
            }
            self.blockValues = blockValues
            plain = []
            plain.reserveCapacity(height)
            for y in 0..<height {
                let row = values[(y * bins)..<((y + 1) * bins)]
                plain.append((row.max() ?? 0) < ScrollingStitcher.flatLevel || (y > 0 && error(y, self, y - 1, tolerant: false) < 1))
            }
        }

        /// How different this outline's `row` is from `other`'s row `otherRow`:
        /// the average difference per bin, leaving out the worst blocks when
        /// `tolerant`.
        func error(_ row: Int, _ other: Outline, _ otherRow: Int, tolerant: Bool) -> Double {
            let blocks = blockStarts.count - 1
            var total = 0.0, worst = 0.0, second = 0.0
            for block in 0..<blocks {
                var sum = 0
                for bin in blockStarts[block]..<blockStarts[block + 1] {
                    sum += abs(Int(values[row * bins + bin]) - Int(other.values[otherRow * other.bins + bin]))
                }
                let average = Double(sum) / Double(max(1, blockStarts[block + 1] - blockStarts[block]))
                total += average
                if average > worst { second = worst; worst = average } else if average > second { second = average }
            }
            let dropped = tolerant ? min(ScrollingStitcher.droppedBlocks, blocks - 1) : 0
            let left = total - (dropped >= 1 ? worst : 0) - (dropped >= 2 ? second : 0)
            return left / Double(blocks - dropped)
        }

        /// How many bins of the two rows differ by more than `mismatchLevel`.
        func mismatches(_ row: Int, _ other: Outline, _ otherRow: Int) -> Int {
            var count = 0
            for bin in 0..<bins where abs(Int(values[row * bins + bin]) - Int(other.values[otherRow * other.bins + bin])) > ScrollingStitcher.mismatchLevel {
                count += 1
            }
            return count
        }

        /// The block averages alone, every block: quick, for the first pass.
        func roughError(_ row: Int, _ other: Outline, _ otherRow: Int) -> Double {
            let blocks = blockStarts.count - 1
            var total = 0
            for block in 0..<blocks {
                total += abs(Int(blockValues[row * blocks + block]) - Int(other.blockValues[otherRow * blocks + block]))
            }
            return Double(total) / Double(blocks)
        }
    }

    // MARK: Pictures out

    /// The whole picture.
    func image() -> CGImage? { Self.image(pixels, width: width, height: height, colorSpace: colorSpace) }

    /// The bottom `rows` rows, for the live preview beside the area.
    func tail(rows: Int) -> CGImage? {
        let count = min(height, max(1, rows))
        return Self.image(Array(pixels[((height - count) * rowBytes)...]), width: width, height: count, colorSpace: colorSpace)
    }

    static func image(_ pixels: [UInt8], width: Int, height: Int, colorSpace: CGColorSpace) -> CGImage? {
        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: colorSpace, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    /// A piece's pixels as RGBA rows, in the piece's own colour space so
    /// nothing is converted on the way in.
    static func rgba(_ image: CGImage, colorSpace: CGColorSpace) -> [UInt8]? {
        var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
                                          bytesPerRow: image.width * 4, space: colorSpace,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return true
        }
        return drawn ? pixels : nil
    }

    static func space(for image: CGImage) -> CGColorSpace {
        if let space = image.colorSpace, space.model == .rgb { return space }
        return CGColorSpace(name: CGColorSpace.sRGB)!
    }
}
