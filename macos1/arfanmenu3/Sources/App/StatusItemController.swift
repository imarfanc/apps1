import AppKit
import Combine

/// The Menu Bar Icon and its two clicks.
///
/// The status item's menu is attached only for the length of one right click.
/// Leaving it attached would make AppKit open it on every click, and a left
/// click would never reach this action at all.
@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    private let model: AppModel
    private let statusItem: NSStatusItem
    private let panel: MenuPanel
    private var observation: AnyCancellable?

    init(model: AppModel) {
        self.model = model
        self.panel = MenuPanel(model: model)
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        super.init()

        updateIcon()
        observation = model.objectWillChange.sink { [weak self] in
            // App Model emits after synchronizing the engines; defer other emissions.
            DispatchQueue.main.async { self?.updateIcon() }
        }
        statusItem.button?.target = self
        statusItem.button?.action = #selector(clicked)
        statusItem.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    static func icon(awake: Bool, color: KeepAwakeColor) -> NSImage? {
        let image = NSImage(systemSymbolName: "cursorarrow.motionlines", accessibilityDescription: "ArfanMenu3")
        if awake {
            let tinted = image?.withSymbolConfiguration(.init(paletteColors: [color.color]))
            tinted?.isTemplate = false
            return tinted
        }
        image?.isTemplate = true
        return image
    }

    private func updateIcon() {
        let awake = model.keepAwakeEngine.isRunning
        statusItem.button?.image = Self.icon(awake: awake, color: model.settings.keepAwakeColor)
        statusItem.button?.toolTip = awake ? "ArfanMenu3 - Keep awake on" : "ArfanMenu3"
    }

    @objc func openSettings() { WindowManager.shared.showSettings() }
    @objc func openFeedback() { FeedbackWindow.shared.show() }

    @objc private func clicked() {
        let event = NSApp.currentEvent
        let isRight = event?.type == .rightMouseUp
            || (event?.type == .leftMouseUp && event?.modifierFlags.contains(.control) == true)
        if isRight { showMenu() } else { togglePopover() }
    }

    /// Left-click drops the Popover from the icon. The Window is a
    /// click further in, from the Popover, the Menu Panel, or ⌘,.
    private func togglePopover() {
        guard let button = statusItem.button else { return }
        WindowManager.shared.popover.toggle(relativeTo: button)
    }

    private func showMenu() {
        let menu = panel.build()
        menu.delegate = self
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
    }

    func menuDidClose(_ menu: NSMenu) {
        // Detach on the next pass: clearing it inside the delegate callback
        // upsets the menu that is still closing.
        DispatchQueue.main.async { [weak self] in self?.statusItem.menu = nil }
    }
}
