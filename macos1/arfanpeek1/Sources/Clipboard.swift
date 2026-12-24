import AppKit

/// Puts a picked element on the clipboard: its text, its picture, or both.
///
/// Clipboard histories such as ArfanMenu3's look at the clipboard twice a second and make one card per change, a picture
/// winning over text. So "both" is two changes: the picture, then the text once a history had time to see the picture.
/// The text also carries a rich version with the picture inside, for apps that take rich text. It has no PNG of its own,
/// or the history would keep that instead of the text.
@MainActor final class Clipboard {
    enum What { case text, image, both }
    /// ArfanMenu3 looks every 0.5 seconds and may be 0.2 late; the rest is for a busy Mac.
    static let gap = Duration.milliseconds(1200)
    let board: NSPasteboard
    private var waiting: (write: () -> Void, change: Int)?

    init(_ board: NSPasteboard) { self.board = board }

    /// Without a screenshot, both is the text. `finished` runs once everything is on the clipboard.
    func copy(_ element: Element, _ what: What, finished: @escaping () -> Void = {}) throws {
        waiting = nil
        switch (what, element.png) {
        case (.text, _), (.both, nil): write([.string:Data(element.summary.utf8)]); finished()
        case (.image, let png?): write([.png:png]); finished()
        case (.image, nil): throw Problem("There is no screenshot of this element.")
        case (.both, let png?):
            write([.png:png])
            let change = board.changeCount
            waiting = ({ [weak self] in
                var types = [NSPasteboard.PasteboardType.string:Data(element.summary.utf8)]
                types[.rtfd] = Self.rich(element, png)
                self?.write(types)
                finished()
            }, change)
            Task {
                try? await Task.sleep(for:Self.gap)
                if waiting?.change == change { finish() }
            }
        }
    }
    /// Writes the waiting text now, unless something else was copied since.
    func finish() {
        guard let waiting else { return }
        self.waiting = nil
        if board.changeCount == waiting.change { waiting.write() }
    }
    private func write(_ types: [NSPasteboard.PasteboardType:Data]) {
        let item = NSPasteboardItem()
        // Text first: some apps take the first type they know.
        for (type, data) in types.sorted(by:{ a, _ in a.key == .string }) { item.setData(data, forType:type) }
        board.clearContents()
        board.writeObjects([item])
    }
    /// The picture above the text, as RTFD.
    private static func rich(_ element: Element, _ png: Data) -> Data? {
        let file = FileWrapper(regularFileWithContents:png)
        file.preferredFilename = "element.png"
        let text = NSMutableAttributedString(attachment:NSTextAttachment(fileWrapper:file))
        text.append(NSAttributedString(string:"\n\n" + element.summary))
        text.addAttribute(.font, value:NSFont.systemFont(ofSize:13), range:NSRange(location:0, length:text.length))
        return text.rtfd(from:NSRange(location:0, length:text.length), documentAttributes:[:])
    }
}
