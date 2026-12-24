import AppKit

/// Return and Escape work wherever the focus is; the text views would otherwise keep them.
private final class PreviewPanel: NSPanel {
    var onKey: ((_ copy: Bool) -> Void)?
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, [36,76,53].contains(event.keyCode) { onKey?(event.keyCode != 53); return }
        super.sendEvent(event)
    }
}

/// Shows a picked element before it is copied. Return copies, Escape cancels.
@MainActor final class PreviewWindow: NSObject, NSWindowDelegate {
    enum Choice { case copy, again, cancel }
    let window: NSWindow
    private var done: ((Choice) -> Void)?

    init(_ element: Element, over parent: NSWindow, done: @escaping (Choice) -> Void) {
        self.done = done
        let panel = PreviewPanel(contentRect:NSRect(x:0,y:0,width:640,height:620), styleMask:[.titled,.closable,.resizable], backing:.buffered, defer:false)
        window = panel
        super.init()
        panel.onKey = { [weak self] copy in self?.finish(copy ? .copy : .cancel) }
        window.title = "Picked Element"
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.minSize = NSSize(width:460,height:460)
        window.delegate = self

        let image = NSImageView()
        image.image = element.screenshot.flatMap { NSImage(contentsOfFile:$0) }
        image.imageScaling = .scaleProportionallyDown
        image.wantsLayer = true
        image.layer?.backgroundColor = NSColor.quaternaryLabelColor.cgColor
        image.setAccessibilityLabel("Element screenshot")
        for axis in [NSLayoutConstraint.Orientation.horizontal,.vertical] {
            image.setContentCompressionResistancePriority(.init(1), for:axis); image.setContentHuggingPriority(.init(1), for:axis)
        }

        let details = NSMutableAttributedString()
        for (name, value) in element.details {
            details.append(NSAttributedString(string:name + "  ", attributes:[.font:NSFont.systemFont(ofSize:11, weight:.semibold), .foregroundColor:NSColor.secondaryLabelColor]))
            details.append(NSAttributedString(string:value + "\n", attributes:[.font:NSFont.monospacedSystemFont(ofSize:11, weight:.regular), .foregroundColor:NSColor.labelColor]))
        }
        let code = NSAttributedString(string:element.html, attributes:[.font:NSFont.monospacedSystemFont(ofSize:11, weight:.regular), .foregroundColor:NSColor.labelColor])

        let copy = NSButton(title:"Copy", target:self, action:#selector(copyElement)); copy.keyEquivalent = "\r"
        let again = NSButton(title:"Pick Again", target:self, action:#selector(pickAgain))
        let cancel = NSButton(title:"Cancel", target:self, action:#selector(cancelPick)); cancel.keyEquivalent = "\u{1b}"
        let buttons = NSStackView(views:[again, NSView(), cancel, copy])

        let stack = NSStackView(views:[image, text(details), text(code), buttons])
        stack.orientation = .vertical; stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top:14,left:14,bottom:14,right:14)
        window.contentView = stack
        for view in stack.arrangedSubviews {
            view.widthAnchor.constraint(equalTo:stack.widthAnchor, constant:-28).isActive = true
        }
        image.heightAnchor.constraint(equalTo:stack.heightAnchor, multiplier:0.28).isActive = true
        stack.arrangedSubviews[1].heightAnchor.constraint(equalTo:stack.heightAnchor, multiplier:0.33).isActive = true

        let page = parent.frame
        window.setContentSize(NSSize(width:640,height:620))
        window.setFrameOrigin(NSPoint(x:page.midX - window.frame.width/2, y:page.midY - window.frame.height/2))
        window.setFrame(window.constrainFrameRect(window.frame, to:parent.screen), display:false)
        parent.addChildWindow(window, ordered:.above)
        window.makeKeyAndOrderFront(nil)
    }
    private func text(_ string: NSAttributedString) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        let view = scroll.documentView as! NSTextView
        view.isEditable = false
        view.textContainerInset = NSSize(width:6,height:6)
        view.textStorage?.setAttributedString(string)
        scroll.borderType = .lineBorder
        return scroll
    }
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
