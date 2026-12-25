import AppKit
import Carbon.HIToolbox

/// Follows the word being typed, from this keyboard and the physical one, and
/// offers ways to finish it. Prediction context stays in memory; completed words
/// are handed to the optional learning callback for aggregate statistics.
final class WordTracker {
    static let contextLimit = 300

    private(set) var word = ""
    /// The text before the word. Always empty unless `keepsContext` is on.
    private(set) var context = ""
    var keepsContext = false { didSet { if !keepsContext { set(context: "", word: word) } } }
    var onChange: (() -> Void)?
    let learning = LearningBuffer()
    var learnsWords = false { didSet { if !learnsWords { learning.reset() } } }
    /// True while a password field has the keyboard. Nothing typed then is followed.
    var isSecure: () -> Bool = { IsSecureEventInputEnabled() || NSWorkspace.shared.frontmostApplication?.processIdentifier == getpid() }
    /// Finishes a partial word. The app asks the macOS spelling service.
    var complete: (String) -> [String] = { word in
        NSSpellChecker.shared.completions(forPartialWordRange: NSRange(location: 0, length: word.utf16.count), in: word,
                                          language: nil, inSpellDocumentWithTag: 0) ?? []
    }

    private func set(context: String, word: String) {
        var context = keepsContext ? context : ""
        if context.count > Self.contextLimit {
            // Cut at a word boundary, so the kept text does not start mid-word.
            context = String(context.suffix(Self.contextLimit))
            if let space = context.firstIndex(of: " ") { context = String(context[context.index(after: space)...]) }
        }
        guard context != self.context || word != self.word else { return }
        self.context = context
        self.word = word
        onChange?()
    }

    private static func joins(_ character: Character) -> Bool { character == "'" || character == "’" }

    func handle(_ input: KeyInput) {
        switch input {
        case .text(let text): typed(text)
        case .deleteBackward: deleteBackward()
        case .other: reset()
        }
    }

    /// Letters extend the word; anything else ends it.
    func typed(_ text: String) {
        guard !text.isEmpty, !isSecure() else { return reset() }
        if learnsWords { learning.typed(text) }
        var context = context, word = word
        for character in text {
            if character.isNewline || character == "\t" {
                // Return sends or starts something new, and Tab moves on: either way the text is behind us.
                (context, word) = ("", "")
            } else if character.isLetter || (Self.joins(character) && !word.isEmpty) {
                word.append(character)
            } else {
                context += word + String(character)
                word = ""
            }
        }
        set(context: context, word: word)
    }

    func deleteBackward() {
        guard !isSecure() else { return reset() }
        learning.deleteBackward()
        var context = context, word = word
        if !word.isEmpty { word.removeLast() } else if !context.isEmpty {
            context.removeLast()
            // Deleting the space after a word puts the cursor back at the end of that word.
            while let last = context.last, last.isLetter || Self.joins(last) {
                word.insert(last, at: word.startIndex)
                context.removeLast()
            }
        }
        set(context: context, word: word)
    }

    func reset() { learning.reset(); set(context: "", word: "") }

    /// Takes the text before the cursor as read from the app in front. It replaces what was pieced
    /// together from keystrokes, but only when the two agree on how the text ends: a read that is
    /// a keystroke behind, or an app that answers with nothing, must not wipe what was typed.
    func adopt(_ text: String) {
        guard keepsContext, !isSecure() else { return }
        let tail = String((context + word).suffix(2))
        guard tail.isEmpty || text.hasSuffix(tail) else { return }
        var context = text, word = ""
        while let last = context.last, last.isLetter || (Self.joins(last) && !word.isEmpty) {
            word.insert(last, at: word.startIndex)
            context.removeLast()
        }
        set(context: context, word: word)
    }

    /// Call after a suggestion was typed in: it, and the space after it, are now part of the text.
    func accept(_ suggestion: String) {
        guard !isSecure() else { return reset() }
        if learnsWords { learning.accept(suggestion) }
        set(context: context + suggestion + " ", word: "")
    }

    func suggestions(limit: Int) -> [String] {
        guard !word.isEmpty else { return [] }
        var seen: Set<String> = [word]
        return Array(complete(word).filter { seen.insert($0).inserted }.prefix(limit))
    }

    /// What to send to turn the typed word into a suggestion, with a space after it.
    func replacement(for suggestion: String) -> (deleting: Int, text: String) {
        suggestion.hasPrefix(word) ? (0, String(suggestion.dropFirst(word.count)) + " ") : (word.count, suggestion + " ")
    }
}

/// The strip of word suggestions above the keys.
final class SuggestionBar: NSView {
    /// The height of one row of suggestions.
    static let height: CGFloat = 38

    var suggestions: [String] = [] { didSet { if suggestions != oldValue { pressed = nil; hovered = nil; needsDisplay = true } } }
    var onPick: ((String) -> Void)?
    /// How many of the leading suggestions came from the AI provider. They get a tinted outline.
    var smartCount = 0 { didSet { if smartCount != oldValue { needsDisplay = true } } }
    /// 1 when the first suggestion is the word exactly as typed, shown in quotes; otherwise 0.
    var literalCount = 0 { didSet { if literalCount != oldValue { needsDisplay = true } } }
    /// Two rows: the provider's words on top, beside the badge, and the local ones below, next to the keys.
    var splitsRows = false { didSet { if splitsRows != oldValue { pressed = nil; hovered = nil; needsDisplay = true } } }
    var rowCount: Int { splitsRows ? 2 : 1 }

    private func title(at index: Int) -> String { index < literalCount ? "“\(suggestions[index])”" : suggestions[index] }
    private func isSmart(_ index: Int) -> Bool { index >= literalCount && index < literalCount + smartCount }
    /// Which row a suggestion goes on: 0 is the top one.
    func row(of index: Int) -> Int { splitsRows && !isSmart(index) ? 1 : 0 }

    /// Who is being asked for suggestions, and how that is going. Drawn at the right end of the strip.
    struct Badge: Equatable {
        var name: String
        var symbol: String
        var activity: Predictor.Activity
        var detail: String
    }
    var badge: Badge? { didSet { if badge != oldValue { toolTip = badge?.detail; needsDisplay = true } } }
    /// Called when the badge is clicked.
    var onBadgeClick: (() -> Void)?
    private let badgeFont = NSFont.systemFont(ofSize: 11, weight: .semibold)

    private var badgeRect: NSRect? {
        guard let badge else { return nil }
        let width = ((badge.name as NSString).size(withAttributes: [.font: badgeFont]).width + 50).rounded()
        return NSRect(x: bounds.width - KeyboardView.padding.right - 2 - width, y: 8, width: width, height: Self.height - 14)
    }
    private var pressed: Int?
    private var hovered: Int? { didSet { if hovered != oldValue { needsDisplay = true } } }
    private let font = NSFont.systemFont(ofSize: 13, weight: .medium)

    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// One pill per suggestion, left to right on its row, as many as fit. The badge ends the top row.
    var pills: [(index: Int, rect: NSRect)] {
        var placed: [(index: Int, rect: NSRect)] = []
        var x = Array(repeating: KeyboardView.padding.left + 2, count: rowCount)
        var full = Array(repeating: false, count: rowCount)
        for index in suggestions.indices {
            let row = row(of: index)
            guard !full[row] else { continue }
            let width = ((title(at: index) as NSString).size(withAttributes: [.font: font]).width + 26).rounded()
            let end = row == 0 ? badgeRect.map { $0.minX - 6 } ?? bounds.width - KeyboardView.padding.right : bounds.width - KeyboardView.padding.right
            guard x[row] + width <= end else { full[row] = true; continue }
            placed.append((index, NSRect(x: x[row], y: CGFloat(row) * Self.height + 5, width: width, height: Self.height - 8)))
            x[row] += width + 6
        }
        return placed
    }

    override func draw(_ dirtyRect: NSRect) {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let ink = NSColor.labelColor
            drawBadge()
            // An empty row keeps its height and says what it is for, so nothing moves while typing.
            let empty = (0..<rowCount).filter { row in !suggestions.indices.contains { self.row(of: $0) == row } }
            for row in empty {
                let text = (row == 0 && splitsRows ? "\(badge?.name ?? "AI") suggestions appear here" : "Suggestions appear here as you type") as NSString
                let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: ink.withAlphaComponent(0.3)]
                let y = CGFloat(row) * Self.height + (Self.height - text.size(withAttributes: attributes).height) / 2 + 1
                text.draw(at: NSPoint(x: KeyboardView.padding.left + 6, y: y), withAttributes: attributes)
            }
            for (index, rect) in pills {
                let shape = NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: 7, yRadius: 7)
                ink.withAlphaComponent(pressed == index ? 0.36 : hovered == index ? 0.18 : 0.11).setFill()
                shape.fill()
                (isSmart(index) ? NSColor.controlAccentColor.withAlphaComponent(0.85) : ink.withAlphaComponent(0.14)).setStroke()
                shape.stroke()
                let text = title(at: index) as NSString
                let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: ink.withAlphaComponent(0.92)]
                let size = text.size(withAttributes: attributes)
                text.draw(at: NSPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2), withAttributes: attributes)
            }
        }
    }

    /// A status light, the provider's symbol and its name: yellow while asking, green after an answer, red after a failure.
    private func drawBadge() {
        guard let badge, let rect = badgeRect else { return }
        let ink = NSColor.labelColor
        let shape = NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: rect.height / 2, yRadius: rect.height / 2)
        ink.withAlphaComponent(0.07).setFill()
        shape.fill()
        let light: NSColor
        switch badge.activity {
        case .idle: light = ink.withAlphaComponent(0.3)
        case .asking: light = .systemYellow
        case .answered: light = .systemGreen
        case .failed: light = .systemRed
        }
        light.setFill()
        NSBezierPath(ovalIn: NSRect(x: rect.minX + 9, y: rect.midY - 3, width: 6, height: 6)).fill()
        let tint = ink.withAlphaComponent(0.75)
        let configuration = NSImage.SymbolConfiguration(pointSize: 11, weight: .semibold).applying(.init(paletteColors: [tint]))
        if let image = NSImage(systemSymbolName: badge.symbol, accessibilityDescription: badge.name)?.withSymbolConfiguration(configuration) {
            image.draw(in: NSRect(x: rect.minX + 21, y: rect.midY - image.size.height / 2, width: image.size.width, height: image.size.height),
                       from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
        let attributes: [NSAttributedString.Key: Any] = [.font: badgeFont, .foregroundColor: tint]
        let size = (badge.name as NSString).size(withAttributes: attributes)
        (badge.name as NSString).draw(at: NSPoint(x: rect.maxX - size.width - 10, y: rect.midY - size.height / 2), withAttributes: attributes)
    }

    private func index(at event: NSEvent) -> Int? {
        let point = convert(event.locationInWindow, from: nil)
        return pills.first { $0.rect.contains(point) }?.index
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self))
    }

    override func mouseMoved(with event: NSEvent) { hovered = index(at: event) }
    override func mouseExited(with event: NSEvent) { hovered = nil }

    override func mouseDown(with event: NSEvent) {
        if badgeRect?.contains(convert(event.locationInWindow, from: nil)) == true {
            onBadgeClick?()
            return
        }
        pressed = index(at: event)
        needsDisplay = true
    }

    /// Picks on release, and only if the pointer is still on the same word.
    override func mouseUp(with event: NSEvent) {
        let picked = pressed.flatMap { $0 == index(at: event) && $0 < suggestions.count ? suggestions[$0] : nil }
        pressed = nil
        needsDisplay = true
        if let picked { onPick?(picked) }
    }
}
