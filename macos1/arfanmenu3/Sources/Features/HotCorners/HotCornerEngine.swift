import AppKit
import Foundation

final class HotCornerEngine: FeatureEngine {
    var usageHandler: (() -> Void)?
    var definitions: () -> [HotCornerDefinition]
    var runActionHandler: ((AssignedAction) -> Void)?
    /// Reports the corner the pointer has just entered, or nil on leaving one,
    /// so the Corners Page can light the matching target up.
    var cornerDidChange: ((HotCornerPosition?) -> Void)?
    private var timer: Timer?
    private var activeCorner: HotCornerPosition?
    private(set) var isRunning = false
    var diagnostic: String? { nil }

    init(definitions: @escaping () -> [HotCornerDefinition]) { self.definitions = definitions }

    func start() {
        guard !isRunning else { return }
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in self?.poll() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        isRunning = true
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        activeCorner = nil
        isRunning = false
    }

    private func poll() {
        guard NSEvent.pressedMouseButtons == 0 else { return }
        let corner = corner(at: NSEvent.mouseLocation)
        guard corner != activeCorner else { return }
        activeCorner = corner
        cornerDidChange?(corner)
        guard let corner,
              let action = definitions().first(where: { $0.position == corner && $0.isConfigured })?.action else { return }
        usageHandler?()
        runActionHandler?(action)
    }

    private func corner(at point: NSPoint) -> HotCornerPosition? {
        let threshold: CGFloat = 4
        for screen in NSScreen.screens where screen.frame.insetBy(dx: -1, dy: -1).contains(point) {
            let frame = screen.frame
            let left = abs(point.x - frame.minX) <= threshold
            let right = abs(point.x - frame.maxX) <= threshold
            let bottom = abs(point.y - frame.minY) <= threshold
            let top = abs(point.y - frame.maxY) <= threshold
            if left && top { return .topLeft }
            if right && top { return .topRight }
            if left && bottom { return .bottomLeft }
            if right && bottom { return .bottomRight }
        }
        return nil
    }
}
