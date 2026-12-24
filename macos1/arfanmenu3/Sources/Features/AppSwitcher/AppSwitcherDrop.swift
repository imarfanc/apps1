import AppKit
import WebKit

/// File URLs stay native; the page reports only the visible app-icon rectangles.
/// Intercepting WebKit's drag destination also prevents navigating to a dropped file.
@MainActor
final class AppSwitcherDropWebView: QuietWebView {
    var dropTargets: [SwitcherHover] = []
    var dragChanged: ((Bool, String?) -> Void)?
    var filesDropped: ((String, [URL]) -> Void)?
    private var dragging = false
    private var highlighted: String?

    override init(frame: NSRect, configuration: WKWebViewConfiguration) {
        super.init(frame: frame, configuration: configuration)
        registerForDraggedTypes([.fileURL])
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    static func fileURLs(from pasteboard: NSPasteboard) -> [URL] {
        (pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? [])
            .filter { $0.isFileURL }
    }
    func target(at point: CGPoint) -> String? {
        guard bounds.contains(point) else { return nil }
        return dropTargets.first {
            CGRect(x: $0.x, y: $0.y, width: $0.width, height: $0.height).contains(point)
        }?.bundleID
    }
    private func pagePoint(_ sender: NSDraggingInfo) -> CGPoint {
        let point = convert(sender.draggingLocation, from: nil)
        return CGPoint(x: point.x, y: isFlipped ? point.y : bounds.height - point.y)
    }
    private func setDrag(active: Bool, target: String?) {
        guard dragging != active || highlighted != target else { return }
        dragging = active; highlighted = target
        dragChanged?(active, target)
    }
    func endFileDrag() { setDrag(active: false, target: nil) }
    func updateFileDrag(pasteboard: NSPasteboard, point: CGPoint, allowsCopy: Bool) -> NSDragOperation {
        let hasFiles = !Self.fileURLs(from: pasteboard).isEmpty
        let id = hasFiles && allowsCopy ? target(at: point) : nil
        setDrag(active: hasFiles, target: id)
        return id == nil ? [] : .copy
    }
    func dropFiles(pasteboard: NSPasteboard, point: CGPoint, allowsCopy: Bool) -> Bool {
        defer { endFileDrag() }
        let urls = Self.fileURLs(from: pasteboard)
        guard allowsCopy, !urls.isEmpty, let id = target(at: point), let filesDropped else { return false }
        filesDropped(id, urls)
        return true
    }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { draggingUpdated(sender) }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        updateFileDrag(pasteboard: sender.draggingPasteboard, point: pagePoint(sender), allowsCopy: sender.draggingSourceOperationMask.contains(.copy))
    }
    override func draggingExited(_ sender: NSDraggingInfo?) { endFileDrag() }
    override func draggingEnded(_ sender: NSDraggingInfo) { endFileDrag() }
    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { draggingUpdated(sender) == .copy }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        dropFiles(pasteboard: sender.draggingPasteboard, point: pagePoint(sender), allowsCopy: sender.draggingSourceOperationMask.contains(.copy))
    }
    override func concludeDragOperation(_ sender: NSDraggingInfo?) { endFileDrag() }
    override func setFrameSize(_ newSize: NSSize) {
        if newSize != frame.size { dropTargets = []; endFileDrag() }
        super.setFrameSize(newSize)
    }
}
