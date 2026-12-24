import AppKit

/// Shows a picked element beside its page before it is copied. Return copies the text, Escape cancels, up and down go to
/// the parent and child.
@MainActor final class PreviewWindow: NSObject, NSWindowDelegate {
    enum Choice { case copy(Clipboard.What), again, cancel }
    static let size = NSSize(width:520, height:700), minimum = NSSize(width:380, height:420)
    let panel: WebPanel
    var window: NSWindow { panel.window }
    private(set) var element: Element
    private weak var page: NSWindow?
    private var done: ((Choice) -> Void)?
    private let onStep: (_ up: Bool) -> Void

    init(_ element: Element, over page: NSWindow, step: @escaping (_ up: Bool) -> Void, done: @escaping (Choice) -> Void) {
        self.element = element; self.page = page; self.done = done; onStep = step
        panel = WebPanel("preview", title:"Picked Element", size:Self.size, minimum:Self.minimum, script:"shiki.js")
        super.init()
        window.delegate = self
        panel.window.onKey = { [weak self] key in
            switch key {
            case 36, 76: self?.finish(.copy(.text))
            case 53: self?.finish(.cancel)
            case 126: self?.onStep(true)
            case 125: self?.onStep(false)
            default: return false
            }
            return true
        }
        panel.onAction = { [weak self] action, _ in
            switch action {
            case "parent": self?.onStep(true)
            case "child": self?.onStep(false)
            case "text": self?.finish(.copy(.text))
            case "image": self?.finish(.copy(.image))
            case "both": self?.finish(.copy(.both))
            case "again": self?.finish(.again)
            case "cancel": self?.finish(.cancel)
            default: break
            }
        }
        show(element)
        place()
        panel.whenDrawn { [weak self] in
            guard let self, self.done != nil, let page = self.page else { return }
            page.addChildWindow(window, ordered:.above)
            window.makeKeyAndOrderFront(nil)
        }
    }
    /// Next to the page, wherever that is now.
    func place() {
        guard let page, let area = (page.screen ?? NSScreen.main)?.visibleFrame else { return }
        let picked = NSRect(x:page.frame.minX + CGFloat(element.x), y:page.frame.maxY - CGFloat(element.y + element.height),
                            width:CGFloat(element.width), height:CGFloat(element.height)).intersection(page.frame)
        // `size` is the content's; the title bar comes on top.
        func whole(_ size: NSSize) -> NSSize { window.frameRect(forContentRect:NSRect(origin:.zero,size:size)).size }
        window.setFrame(Beside.place(whole(Self.size), minimum:whole(Self.minimum), page:page.frame, element:picked, in:area), display:false)
    }
    func show(_ element: Element) {
        self.element = element
        guard var state = (try? JSONSerialization.jsonObject(with:JSONEncoder().encode(element))) as? [String:Any] else { return }
        if let png = element.png { state["image"] = "data:image/png;base64," + png.base64EncodedString() }
        panel.render(state)
    }
    func cancelPick() { finish(.cancel) }
    func windowWillClose(_ notification: Notification) { finish(.cancel) }
    private func finish(_ choice: Choice) {
        guard let done else { return }
        self.done = nil
        window.parent?.removeChildWindow(window)
        window.orderOut(nil)
        done(choice)
    }
}
