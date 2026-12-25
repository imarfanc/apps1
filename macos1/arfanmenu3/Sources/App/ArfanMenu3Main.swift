import AppKit
import ApplicationServices

/// Pure AppKit on purpose. SwiftUI's `MenuBarExtra` cannot tell a left click
/// from a right click on the status item, and ArfanMenu3 needs both: right opens the
/// Menu Panel, left opens the Popover.
@main
enum ArfanMenu3Main {
    static func main() {
        // Started as the Permissions Page's probe, it prints what macOS allows and exits.
        PermissionProbe.runIfAsked()
        // Started as the center switcher's ⌘Tab guard, it does only that.
        if let app = NativeCommandTab.guardedApp(arguments: CommandLine.arguments) { NativeCommandTab.runGuard(for: app) }
        // A script that exits before reading all of its stdin must produce a
        // write error in the Script Runner, not a SIGPIPE that kills the app.
        signal(SIGPIPE, SIG_IGN)
        // Bound every Accessibility call app-wide, so a hung target app cannot
        // freeze the main thread for the 6-second system default.
        AccessibilityTimeout.install()
        LegacyIdentity.migrate()
        DebugMode.migrateConfigFile()
        let application = NSApplication.shared
        let delegate = AppDelegate()
        application.delegate = delegate
        application.setActivationPolicy(.accessory)
        application.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var model: AppModel?
    private var launcherServer: LauncherServer?
    private var statusItem: StatusItemController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let model = AppModel()
        self.model = model
        do {
            launcherServer = try LauncherServer(handle: model.launcherControl)
        } catch {
            NSLog("Launcher control unavailable: %@", String(describing: error))
        }
        WindowManager.shared.configure(model: model)
        statusItem = StatusItemController(model: model)
        NSApp.mainMenu = MainMenu.build(settingsTarget: statusItem)
        if let route = AppRestart.takeReopenRoute() {
            if route == PermissionIntro.windowRoute { WindowManager.shared.showPermissions() }
            else { WindowManager.shared.showSettings(route: route) }
        } else if PermissionIntro.shouldShow(accessibilityGranted: model.permissions.accessibilityGranted) {
            PermissionIntro.markShown()
            WindowManager.shared.showPermissions()
        } else if model.settings.openWindowAtStartup {
            WindowManager.shared.showSettings()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        launcherServer = nil
        model?.statistics.setKeepAwakeRunning(false)
        model?.statistics.flush()
        model?.clipboardHistory.saveNow()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        // No route: the window comes back on whichever Section and Page it was left on.
        WindowManager.shared.show()
        return true
    }
}

/// The app menu exists only so ⌘Q, ⌘W, and the standard editing shortcuts work
/// inside the web views; the Menu Panel is what users actually read.
@MainActor
private enum MainMenu {
    static func build(settingsTarget: StatusItemController?) -> NSMenu {
        let menuBar = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        let settings = appMenu.addItem(withTitle: "Settings…", action: #selector(StatusItemController.openSettings), keyEquivalent: ",")
        settings.target = settingsTarget
        let feedback = appMenu.addItem(withTitle: "Feedback…", action: #selector(StatusItemController.openFeedback), keyEquivalent: "")
        feedback.target = settingsTarget
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide ArfanMenu3", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: "Quit ArfanMenu3", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        menuBar.addItem(appItem)

        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu
        menuBar.addItem(editItem)

        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowItem.submenu = windowMenu
        menuBar.addItem(windowItem)
        NSApp.windowsMenu = windowMenu

        // Help is where a Mac app keeps "send feedback"; macOS adds its search field here too.
        let helpItem = NSMenuItem()
        let helpMenu = NSMenu(title: "Help")
        let helpFeedback = helpMenu.addItem(withTitle: "Send Feedback…", action: #selector(StatusItemController.openFeedback), keyEquivalent: "")
        helpFeedback.target = settingsTarget
        helpItem.submenu = helpMenu
        menuBar.addItem(helpItem)
        NSApp.helpMenu = helpMenu

        return menuBar
    }
}
