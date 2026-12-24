import AppKit

/// Return opens the selected recent, Delete takes it off the list.
private final class RecentsTable: NSTableView {
    var onOpen: (() -> Void)?, onDelete: (() -> Void)?
    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 36, 76: onOpen?()
        case 51, 117: onDelete?()
        default: super.keyDown(with:event)
        }
    }
}

/// The New Window window: an address field above the pages opened before.
@MainActor final class OpenWindow: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
    let window: NSWindow
    let field = NSTextField()
    let table: NSTableView
    private let recents: Recents
    private let open: (URL) -> Void
    private let problem = NSTextField(wrappingLabelWithString:"")
    private let none = NSTextField(labelWithString:"Pages you open will be listed here.")
    private let clear = NSButton()

    init(_ recents: Recents, choose: @escaping () -> Void, open: @escaping (URL) -> Void) {
        self.recents = recents; self.open = open
        let table = RecentsTable()
        self.table = table
        window = NSWindow(contentRect:NSRect(x:0,y:0,width:520,height:460), styleMask:[.titled,.closable,.resizable], backing:.buffered, defer:false)
        self.choose = choose
        super.init()
        window.title = "New Window"
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width:380,height:280)

        field.placeholderString = "URL, localhost:8000 or HTML file"
        field.font = .systemFont(ofSize:14); field.controlSize = .large
        field.delegate = self
        field.setAccessibilityLabel("Page to open")
        let go = NSButton(title:"Open", target:self, action:#selector(openTyped)); go.keyEquivalent = "\r"; go.controlSize = .large
        let file = NSButton(title:"Choose File…", target:self, action:#selector(chooseFile)); file.controlSize = .large
        for button in [go, file] { button.setContentHuggingPriority(.required, for:.horizontal); button.setContentCompressionResistancePriority(.required, for:.horizontal) }
        let top = NSStackView(views:[field, file, go])
        problem.textColor = .systemRed; problem.isHidden = true

        let heading = NSTextField(labelWithString:"Recents")
        heading.font = .systemFont(ofSize:12, weight:.semibold); heading.textColor = .secondaryLabelColor
        clear.title = "Clear"; clear.target = self; clear.action = #selector(clearAll); clear.controlSize = .small; clear.bezelStyle = .accessoryBarAction
        let middle = NSStackView(views:[heading, NSView(), clear])

        let column = NSTableColumn(identifier:.init("page")); column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.headerView = nil; table.style = .inset; table.rowHeight = 42
        table.dataSource = self; table.delegate = self
        table.target = self; table.action = #selector(openClicked)
        table.setAccessibilityLabel("Recents")
        table.onOpen = { [weak self] in self?.openRow(table.selectedRow) }
        table.onDelete = { [weak self] in self?.remove(table.selectedRow) }
        let menu = NSMenu(); menu.addItem(withTitle:"Remove from Recents", action:#selector(removeClicked), keyEquivalent:"").target = self
        table.menu = menu
        let scroll = NSScrollView()
        scroll.documentView = table; scroll.hasVerticalScroller = true; scroll.borderType = .noBorder; scroll.drawsBackground = false
        table.backgroundColor = .clear
        none.textColor = .tertiaryLabelColor

        let stack = NSStackView(views:[top, problem, middle, scroll])
        stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top:16,left:16,bottom:12,right:16)
        stack.setCustomSpacing(16, after:top)
        for view in stack.arrangedSubviews { view.widthAnchor.constraint(equalTo:stack.widthAnchor, constant:-32).isActive = true }
        window.contentView = stack
        none.translatesAutoresizingMaskIntoConstraints = false
        stack.addSubview(none)
        NSLayoutConstraint.activate([none.centerXAnchor.constraint(equalTo:scroll.centerXAnchor), none.centerYAnchor.constraint(equalTo:scroll.centerYAnchor)])
        window.center()
        recents.onChange = { [weak self] in self?.refresh() }
        refresh()
    }
    private let choose: () -> Void

    func show() {
        field.stringValue = ""; problem.isHidden = true
        table.deselectAll(nil)
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(field)
    }
    private func refresh() {
        let selected = table.selectedRow
        table.reloadData()
        if selected >= 0, !recents.items.isEmpty { table.selectRowIndexes([min(selected, recents.items.count - 1)], byExtendingSelection:false) }
        none.isHidden = !recents.items.isEmpty
        clear.isHidden = recents.items.isEmpty
    }

    // MARK: Actions

    @objc func openTyped() {
        // With the list in use, Return means the selected page.
        if window.firstResponder === table { openRow(table.selectedRow); return }
        go(field.stringValue)
    }
    @objc func openClicked() { openRow(table.clickedRow) }
    func openRow(_ row: Int) { if recents.items.indices.contains(row) { go(recents.items[row].url) } }
    private func go(_ text: String) {
        do {
            let url = try PageURL.parse(text)
            window.close()
            open(url)
        } catch { problem.stringValue = error.localizedDescription; problem.isHidden = false; NSSound.beep() }
    }
    @objc func chooseFile() { window.close(); choose() }
    @objc func clearAll() { recents.clear() }
    @objc func removeClicked() { remove(table.clickedRow) }
    private func remove(_ row: Int) { if recents.items.indices.contains(row) { recents.remove(recents.items[row]) } }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        if command == #selector(NSResponder.cancelOperation(_:)) { window.close(); return true }
        guard command == #selector(NSResponder.moveDown(_:)), !recents.items.isEmpty else { return false }
        window.makeFirstResponder(table)
        table.selectRowIndexes([0], byExtendingSelection:false)
        return true
    }
    func controlTextDidChange(_ notification: Notification) { problem.isHidden = true }

    // MARK: List

    func numberOfRows(in tableView: NSTableView) -> Int { recents.items.count }
    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        let item = recents.items[row], url = URL(string:item.url), isFile = url?.isFileURL == true
        let place = isFile ? ((url?.path ?? "") as NSString).abbreviatingWithTildeInPath : item.url
        let cell = NSTableCellView()
        let image = NSImageView()
        image.image = item.icon.flatMap(NSImage.init(data:)) ?? NSImage(systemSymbolName:isFile ? "doc.text" : "globe", accessibilityDescription:nil)
        image.contentTintColor = .secondaryLabelColor
        image.imageScaling = .scaleProportionallyUpOrDown
        let title = NSTextField(labelWithString:item.title.isEmpty ? url?.lastPathComponent ?? place : item.title)
        let address = NSTextField(labelWithString:place)
        title.lineBreakMode = .byTruncatingTail; address.lineBreakMode = .byTruncatingMiddle
        address.font = .systemFont(ofSize:11); address.textColor = .secondaryLabelColor
        for label in [title, address] { label.setContentCompressionResistancePriority(.init(1), for:.horizontal) }
        let labels = NSStackView(views:[title, address])
        labels.orientation = .vertical; labels.alignment = .leading; labels.spacing = 1
        cell.textField = title; cell.imageView = image; cell.toolTip = place
        for view in [image, labels] { view.translatesAutoresizingMaskIntoConstraints = false; cell.addSubview(view) }
        NSLayoutConstraint.activate([
            image.leadingAnchor.constraint(equalTo:cell.leadingAnchor, constant:4), image.centerYAnchor.constraint(equalTo:cell.centerYAnchor),
            image.widthAnchor.constraint(equalToConstant:22), image.heightAnchor.constraint(equalToConstant:22),
            labels.leadingAnchor.constraint(equalTo:image.trailingAnchor, constant:10), labels.trailingAnchor.constraint(equalTo:cell.trailingAnchor, constant:-4),
            labels.centerYAnchor.constraint(equalTo:cell.centerYAnchor)
        ])
        return cell
    }
}
