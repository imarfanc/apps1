#if SELFTEST
import AppKit

/// The Clipboard History without the real clipboard: a private pasteboard and
/// a folder in the temporary directory. Nothing is pasted into any app.
@MainActor
enum ClipboardSelfTest {
    // Even constructing a history normally loads the live list before monitoring starts.
    static let modelBoard = NSPasteboard.withUniqueName()
    static let modelRoot = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

    static func modelHistory() -> ClipboardHistory {
        ClipboardHistory(directory: modelRoot.appendingPathComponent(UUID().uuidString), pasteboard: modelBoard)
    }

    static func cleanUpModels() {
        modelBoard.releaseGlobally()
        try? FileManager.default.removeItem(at: modelRoot)
    }

    static func run() -> [String] {
        _ = NSApplication.shared
        var failures: [String] = []
        func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
            if !condition() { failures.append("Clipboard: " + message) }
        }

        // --- options ---------------------------------------------------------
        let empty = try? JSONDecoder().decode(ClipboardOptions.self, from: Data("{}".utf8))
        expect(empty == ClipboardOptions(), "an empty saved value loads as the defaults")
        let options = ClipboardOptions()
        expect(options.isValid && options.enabled && options.layout == .bottom && options.pasteOnReturn && !options.pinnedInMain && options.boardResetMinutes == 3 && options.tintBoards && options.keepCount == 200,
               "the defaults: on, along the bottom, Return pastes, 200 kept")
        var bad = ClipboardOptions()
        bad.look.radius = 40
        expect(!bad.isValid, "an absurd corner is refused")
        bad = ClipboardOptions(); bad.keepCount = 0
        expect(!bad.isValid, "keeping nothing is refused")
        for (type, payload) in [
            ("settings.set", ["key": "clipboardOptions", "value": ["layout": "left", "look": ["size": "l", "header": "kind"]]]),
            ("settings.set", ["key": "clipboardOptions", "value": ["look": ["iconStyle": "larger"]]]),
            ("settings.set", ["key": "clipboardHotkey", "value": NSNull()]),
            ("clipboard.paste", ["id": UUID().uuidString]),
            ("clipboard.pin", ["id": UUID().uuidString, "pinned": true]),
            ("clipboard.items", [:]),
            ("clipboard.clear", [:]),
            ("clipboard.trash", ["id": UUID().uuidString]),
            ("clipboard.restore", ["id": UUID().uuidString]),
            ("clipboard.emptyTrash", [:]),
            ("clipboard.rename", ["id": UUID().uuidString, "name": "Invoice note"]),
            ("clipboard.rename", ["id": UUID().uuidString, "name": NSNull()]),
        ] as [(String, [String: Any])] {
            expect((try? BridgeRequest.decode(type: type, payload: payload)) != nil, "bridge decodes \(type)")
        }
        for (type, payload) in [
            ("clipboard.paste", ["id": "not-a-uuid"]),
            ("clipboard.pin", ["id": UUID().uuidString]),
            ("clipboard.trash", ["id": "not-a-uuid"]),
            ("clipboard.rename", ["id": UUID().uuidString, "name": 42]),
            ("settings.set", ["key": "clipboardOptions", "value": ["keepCount": 0]]),
            ("settings.set", ["key": "clipboardOptions", "value": ["look": ["iconStyle": "huge"]]]),
        ] as [(String, [String: Any])] {
            expect((try? BridgeRequest.decode(type: type, payload: payload)) == nil, "bridge refuses a bad \(type)")
        }

        // --- reading what was copied ----------------------------------------
        expect(ClipboardItem.link(in: " https://pasteapp.io/ ")?.host == "pasteapp.io", "a lone web address is a link")
        expect(ClipboardItem.link(in: "see https://pasteapp.io") == nil, "a sentence with an address is text")
        expect(ClipboardItem.hexColor(in: "#f63") == "#FF6633" && ClipboardItem.hexColor(in: "ff6633") == nil, "#RGB is a colour; bare hex is not")
        expect(ClipboardItem.looksLikeCode("func a() {\n    return 1\n}"), "indented code reads as code")
        expect(!ClipboardItem.looksLikeCode("Dear Sam,\nThanks for the invoice.\nBest"), "a letter reads as text")

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("arfanmenu3-clipboard-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let board = NSPasteboard(name: NSPasteboard.Name("arfanmenu3.selftest.\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        var current = ClipboardOptions()
        current.keepCount = 3
        let history = ClipboardHistory(directory: folder, pasteboard: board)
        history.options = { current }

        func copy(_ text: String, extra: [String: String] = [:]) {
            board.clearContents()
            board.setString(text, forType: .string)
            for (type, value) in extra { board.setString(value, forType: NSPasteboard.PasteboardType(type)) }
        }
        copy("hello")
        expect(history.capture(app: "Notes", bundleID: "com.apple.Notes") && history.items.first?.kind == .text, "text is kept")
        copy("https://example.com/page", extra: ["public.url-name": "An example"])
        history.capture(app: "Safari", bundleID: "com.apple.Safari")
        expect(history.items.first?.kind == .link && history.items.first?.title == "An example", "a link keeps its page title")
        copy("secret", extra: ["org.nspasteboard.ConcealedType": ""])
        expect(!history.capture(app: "1Password", bundleID: "com.example.vault"), "a copy marked private is never kept")
        copy("from the keychain")
        expect(!history.capture(app: "Keychain Access", bundleID: "com.apple.keychainaccess"), "an ignored app's copy is not kept")
        copy("hello")
        history.capture(app: "Mail", bundleID: "com.apple.mail")
        expect(history.items.count == 2 && history.items.first?.text == "hello" && history.items.first?.app == "Mail",
               "copying the same text again moves it to the front instead of adding it twice")

        // Pictures and colours.
        let image = NSImage(size: NSSize(width: 4, height: 3), flipped: false) { rect in NSColor.systemRed.setFill(); rect.fill(); return true }
        board.clearContents()
        board.writeObjects([image])
        history.capture(app: "Preview", bundleID: "com.apple.Preview")
        let picture = history.items.first
        expect(picture?.kind == .image && picture?.image != nil && (picture?.width ?? 0) > 0, "a picture is kept with its size")
        expect(picture.flatMap { $0.image }.map { FileManager.default.fileExists(atPath: folder.appendingPathComponent("images").appendingPathComponent($0).path) } == true,
               "the picture is saved as a file")
        expect((history.payload.first?["thumb"] as? String)?.hasPrefix("data:image/jpeg;base64,") == true, "the page gets a small picture of it")

        // Pins and the count.
        if let link = history.items.first(where: { $0.kind == .link }) { history.setPinned(id: link.id, true) }
        copy("#00ff88")
        history.capture(app: "Notes", bundleID: "com.apple.Notes")
        expect(history.items.first?.kind == .color && history.items.first?.text == "#00FF88", "a colour code is a colour")
        copy("one more")
        history.capture(app: "Notes", bundleID: "com.apple.Notes")
        expect(history.items.filter { !$0.pinned }.count == 3 && history.items.contains { $0.pinned && $0.kind == .link },
               "only the newest unpinned items up to the count stay, and a pinned one is never dropped")
        expect(!history.items.contains { $0.text == "hello" }, "the oldest unpinned item went")

        // Back onto the clipboard.
        if let colour = history.items.first(where: { $0.kind == .color }) {
            expect(history.write(id: colour.id) == nil && board.string(forType: .string) == "#00FF88", "an item goes back on the clipboard")
            expect(history.items.first?.id == colour.id, "and moves to the front")
            history.check()
            expect(history.items.filter { $0.kind == .color }.count == 1, "putting it back is not a new copy")
        }
        expect(history.write(id: UUID()) != nil, "an unknown item says why it can't be copied")

        // Names, the Trash and restoring.
        if let named = history.items.first(where: { !$0.pinned }) {
            history.rename(id: named.id, to: "  Shared colour  ")
            expect(history.items.first { $0.id == named.id }?.name == "Shared colour", "a custom name is kept, trimmed")
            history.rename(id: named.id, to: String(repeating: "x", count: 500))
            expect(history.items.first { $0.id == named.id }?.name?.count == ClipboardHistory.maximumName, "a long name is cut to the longest allowed")
            history.rename(id: named.id, to: "Shared colour")
            let countBefore = history.items.count
            history.trash(id: named.id)
            expect(history.items.count == countBefore && history.items.first { $0.id == named.id }?.trashedAt != nil, "Delete moves a card to the Trash")
            expect(history.payload.first { $0["id"] as? String == named.id.uuidString }?["trashed"] as? Bool == true, "the page is told it is in the Trash")
            history.restore(id: named.id)
            expect(history.items.first { $0.id == named.id }?.trashedAt == nil && history.items.first { $0.id == named.id }?.name == "Shared colour",
                   "restoring brings it back with its name")
            history.trash(id: named.id, now: Date().addingTimeInterval(-(ClipboardHistory.trashDays + 1) * 86_400))
            history.prune()
            expect(!history.items.contains { $0.id == named.id }, "a card in the Trash longer than its days is deleted")
        }
        if let pinnedCard = history.items.first(where: { $0.pinned }) {
            history.trash(id: pinnedCard.id)
            history.prune()
            expect(history.items.contains { $0.id == pinnedCard.id && $0.pinned }, "a pinned card in the Trash keeps its pin")
            history.emptyTrash()
            expect(!history.items.contains { $0.id == pinnedCard.id } && !history.items.contains { $0.trashedAt != nil }, "Clear empties the Trash")
            copy("pinned again")
            history.capture(app: "Notes", bundleID: "com.apple.Notes")
            if let again = history.items.first { history.setPinned(id: again.id, true) }
        }
        let older = Data(#"[{"id":"\#(UUID().uuidString)","kind":"text","text":"old","copiedAt":0,"pinned":false,"fingerprint":"text:old"}]"#.utf8)
        expect((try? JSONDecoder().decode([ClipboardItem].self, from: older))?.first.map { $0.name == nil && $0.trashedAt == nil } == true,
               "a history saved before names and the Trash still loads")

        // Saved and read back.
        history.saveNow()
        let again = ClipboardHistory(directory: folder, pasteboard: board)
        expect(again.items.map(\.id) == history.items.map(\.id) && again.items.contains { $0.pinned }, "the history is saved and read back, pins too")
        history.clear()
        expect(history.items.count == 1 && history.items[0].pinned, "Clear keeps pinned items")
        history.clear(pinned: true)
        expect(history.items.isEmpty, "clearing pinned too empties it")

        // Panel frames.
        let screen = NSRect(x: 0, y: 25, width: 1440, height: 850)
        var layout = ClipboardOptions()
        let shelf = ClipboardPanelManager.frame(for: layout, in: screen)
        expect(shelf.minY == screen.minY + 10 && shelf.width == 1420 && shelf.height == 340, "the shelf runs along the bottom, a card tall plus its bar")
        layout.layout = .right
        let side = ClipboardPanelManager.frame(for: layout, in: screen)
        expect(side.maxX == screen.maxX - 10 && side.width == 360 && side.height == 830, "the right column runs the screen's height")
        layout.layout = .window
        let window = ClipboardPanelManager.frame(for: layout, in: screen)
        expect(abs(window.midX - screen.midX) < 1 && window.size == ClipboardPanelManager.windowSize, "the window sits in the middle")
        return failures
    }
}
#endif
