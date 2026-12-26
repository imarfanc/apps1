import AppKit
import SwiftUI

@MainActor
final class InputNotificationManager {
    static let shared = InputNotificationManager()
    private var panel: NSPanel?
    private var dismissal: DispatchWorkItem?

    /// A problem gets a larger panel for longer, since its detail is a sentence to read.
    func show(symbol: String, title: String, detail: String, isProblem: Bool = false) {
        let size = isProblem ? NSSize(width: 380, height: 100) : NSSize(width: 250, height: 76)
        dismissal?.cancel()
        let panel = panel ?? makePanel()
        panel.contentView = NSHostingView(rootView: InputNotificationView(symbol: symbol, title: title, detail: detail, size: size))
        panel.setContentSize(size)
        position(panel)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.14
            panel.animator().alphaValue = 1
        }

        let dismissal = DispatchWorkItem { [weak self, weak panel] in
            guard let panel else { return }
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.2
                panel.animator().alphaValue = 0
            }, completionHandler: {
                panel.orderOut(nil)
                Task { @MainActor [weak self] in self?.dismissal = nil }
            })
        }
        self.dismissal = dismissal
        DispatchQueue.main.asyncAfter(deadline: .now() + (isProblem ? 3 : 0.9), execute: dismissal)
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 250, height: 76),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        self.panel = panel
        return panel
    }

    private func position(_ panel: NSPanel) {
        let screen = NSScreen.main ?? NSScreen.screens.first
        guard let frame = screen?.visibleFrame else { return }
        panel.setFrameOrigin(NSPoint(x: frame.midX - panel.frame.width / 2,
                                     y: frame.minY + frame.height * 0.18))
    }
}

private struct InputNotificationView: View {
    let symbol: String
    let title: String
    let detail: String
    let size: NSSize

    var body: some View {
        HStack(spacing: 13) {
            Image(systemName: symbol)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(.tint)
                .frame(width: 42, height: 42)
                .background(Color.accentColor.opacity(0.14), in: Circle())
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline).lineLimit(1)
                Text(detail)
                    .font(.system(.callout, design: .rounded).weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .frame(width: size.width, height: size.height)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.primary.opacity(0.1)))
    }
}
