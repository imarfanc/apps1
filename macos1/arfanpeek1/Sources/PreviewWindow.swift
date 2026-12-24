import AppKit

/// Return, Escape and the arrows work wherever the focus is; the text views would otherwise keep them.
private final class PreviewPanel: NSPanel {
    var onKey: ((UInt16) -> Bool)?
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, event.modifierFlags.intersection([.command,.shift,.option,.control]).isEmpty, onKey?(event.keyCode) == true { return }
        super.sendEvent(event)
    }
}

/// Shows a picked element before it is copied. Return copies, Escape cancels, up and down go to the parent and child.
@MainActor final class PreviewWindow: NSObject, NSWindowDelegate {
    enum Choice { case copy, again, cancel }
    let window: NSWindow
    let code = PreviewWindow.text(), details = PreviewWindow.text()
    private(set) var element: Element
    private let image = NSImageView()
    private var done: ((Choice) -> Void)?
    private let onStep: (_ up: Bool) -> Void
    private static let mono = NSFont.monospacedSystemFont(ofSize:11, weight:.regular)

    init(_ element: Element, over parent: NSWindow, step: @escaping (_ up: Bool) -> Void, done: @escaping (Choice) -> Void) {
        self.element = element; self.done = done; onStep = step
        let panel = PreviewPanel(contentRect:NSRect(x:0,y:0,width:640,height:620), styleMask:[.titled,.closable,.resizable], backing:.buffered, defer:false)
        window = panel
        super.init()
        panel.onKey = { [weak self] key in
            switch key {
            case 36, 76: self?.finish(.copy)
            case 53: self?.finish(.cancel)
            case 126: self?.parentElement()
            case 125: self?.childElement()
            default: return false
            }
            return true
        }
        window.title = "Picked Element"
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.minSize = NSSize(width:460,height:460)
        window.delegate = self

        image.imageScaling = .scaleProportionallyDown
        image.wantsLayer = true
        image.layer?.backgroundColor = NSColor.quaternaryLabelColor.cgColor
        image.setAccessibilityLabel("Element screenshot")
        for axis in [NSLayoutConstraint.Orientation.horizontal,.vertical] {
            image.setContentCompressionResistancePriority(.init(1), for:axis); image.setContentHuggingPriority(.init(1), for:axis)
        }
        let copy = NSButton(title:"Copy", target:self, action:#selector(copyElement)); copy.keyEquivalent = "\r"
        let again = NSButton(title:"Pick Again", target:self, action:#selector(pickAgain))
        let cancel = NSButton(title:"Cancel", target:self, action:#selector(cancelPick)); cancel.keyEquivalent = "\u{1b}"
        func arrow(_ title: String, _ symbol: String, _ tip: String, _ action: Selector) -> NSButton {
            let button = NSButton(title:title, target:self, action:action)
            button.image = NSImage(systemSymbolName:symbol, accessibilityDescription:nil); button.imagePosition = .imageLeading
            button.toolTip = tip
            return button
        }
        let up = arrow("Parent", "arrow.up", "Go to the parent element (↑)", #selector(parentElement))
        let down = arrow("Child", "arrow.down", "Go to the child element (↓)", #selector(childElement))
        let buttons = NSStackView(views:[up, down, again, NSView(), cancel, copy])

        let detailsBox = details.enclosingScrollView!
        let stack = NSStackView(views:[image, detailsBox, code.enclosingScrollView!, buttons])
        stack.orientation = .vertical; stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top:14,left:14,bottom:14,right:14)
        window.contentView = stack
        for view in stack.arrangedSubviews { view.widthAnchor.constraint(equalTo:stack.widthAnchor, constant:-28).isActive = true }
        image.heightAnchor.constraint(equalTo:stack.heightAnchor, multiplier:0.28).isActive = true
        detailsBox.heightAnchor.constraint(equalTo:stack.heightAnchor, multiplier:0.33).isActive = true
        show(element)

        let page = parent.frame
        window.setContentSize(NSSize(width:640,height:620))
        window.setFrameOrigin(NSPoint(x:page.midX - window.frame.width/2, y:page.midY - window.frame.height/2))
        window.setFrame(window.constrainFrameRect(window.frame, to:parent.screen), display:false)
        parent.addChildWindow(window, ordered:.above)
        window.makeKeyAndOrderFront(nil)
    }

    func show(_ element: Element) {
        self.element = element
        image.image = element.screenshot.flatMap { NSImage(contentsOfFile:$0) }
        let rows = NSMutableAttributedString()
        for (name, value) in element.details {
            rows.append(NSAttributedString(string:name + "  ", attributes:[.font:NSFont.systemFont(ofSize:11, weight:.semibold), .foregroundColor:NSColor.secondaryLabelColor]))
            rows.append(NSAttributedString(string:value + "\n", attributes:[.font:Self.mono, .foregroundColor:NSColor.labelColor]))
        }
        details.textStorage?.setAttributedString(rows)
        code.textStorage?.setAttributedString(NSAttributedString(string:element.html, attributes:[.font:Self.mono, .foregroundColor:NSColor.labelColor]))
        for view in [details, code] { view.scroll(.zero) }
        Task {
            // Colors go on top of the plain text, unless another element is showing by then.
            guard let tokens = await Highlighter.shared.tokens(element.html), self.element.html == element.html, let storage = code.textStorage else { return }
            guard tokens.map(\.text).joined() == storage.string else { return }
            storage.beginEditing()
            var start = 0
            for token in tokens {
                let length = token.text.utf16.count
                if !token.light.isEmpty { storage.addAttribute(.foregroundColor, value:NSColor.pair(token.light, token.dark), range:NSRange(location:start, length:length)) }
                start += length
            }
            storage.endEditing()
        }
    }
    private static func text() -> NSTextView {
        let scroll = NSTextView.scrollableTextView()
        scroll.borderType = .lineBorder
        let view = scroll.documentView as! NSTextView
        view.isEditable = false
        view.textContainerInset = NSSize(width:6,height:6)
        return view
    }
    @objc func parentElement() { onStep(true) }
    @objc func childElement() { onStep(false) }
    @objc func copyElement() { finish(.copy) }
    @objc func pickAgain() { finish(.again) }
    @objc func cancelPick() { finish(.cancel) }
    func windowWillClose(_ notification: Notification) { finish(.cancel) }
    private func finish(_ choice: Choice) {
        guard let done else { return }
        self.done = nil
        window.parent?.removeChildWindow(window)
        window.orderOut(nil)
        done(choice)
    }
}
