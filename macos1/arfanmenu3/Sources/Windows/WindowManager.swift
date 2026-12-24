import AppKit
import Combine

/// The one Web Window. The app used to carry three windows; they are now three
/// Sections inside this one, so the old names survive as routes into it.
enum MainWindow {
    static let title = "ArfanMenu3"
    static let defaultSize = NSSize(width: 1000, height: 680)
    static let minimumSize = NSSize(width: 820, height: 560)
    /// The page file the window loads.
    static let page = "main"
    static let autosaveName = "Menu3.Main"

    /// Every Sidebar route the window understands in a `navigate` event: the
    /// Settings Pages, the Preset Pages, and the Custom Shortcuts group. A
    /// Section's own name means that Section at the page it was last on.
    static let routes: [String] = [
        "settings", "presets", "home", "permissions", "mouse", "keyboard", "trackpad", "corners", "dock", "finder", "screenshots", "clipboard", "extras", "menuBarItems", "appPalette", "appSwitcher", "quickPanel", "launcher", "statistics", "transfer", "about", "debug",
        "launch", "quit", "windows", "browser", "shortcuts",
    ]

    /// What a `window.open` name means now that there is one window. The three
    /// old window names are Sections, and each returns to where it was left.
    static func route(forName name: String) -> String? {
        ["settings", "presets", "shortcuts"].contains(name) ? name : nil
    }

    /// Names `window.open` accepts: the window itself and the three Sections.
    static func accepts(name: String) -> Bool {
        name == page || route(forName: name) != nil
    }
}

/// Owns every web surface — the Web Windows, the Popover, the Quick Panel and the App Launcher —
/// and the Dock presence that follows the windows.
@MainActor
final class WindowManager {
    static let shared = WindowManager()
    private var model: AppModel?
    private var bridge: WebBridge?
    private var mainWindow: WebWindow?
    /// The standalone Permissions window (permissions.html), built on first use.
    private var permissionsWindow: WebWindow?
    private let dock = DockPresence()
    private var cancellables: Set<AnyCancellable> = []
    let popover = WebPopover()

    func configure(model: AppModel) {
        self.model = model
        bridge = WebBridge(model: model)
        model.stateDidChange = { [weak self] in self?.broadcastState() }
        model.eventDidOccur = { [weak self] event, payload in self?.broadcast(event: event, payload: payload) }
        dock.observe { [weak self] in self?.visibleWindows.isEmpty == false }
        dock.mode = model.settings.dockIconMode
        // `@Published` emits in `willSet`; read the new value on the next pass.
        model.settings.$dockIconMode.dropFirst().sink { [weak self] mode in
            DispatchQueue.main.async { self?.dock.mode = mode }
        }.store(in: &cancellables)
        model.appSwitcherPanel.contentDidLoad = { [weak self] content in self?.attach(content) }
        model.launcherPanel.contentDidLoad = { [weak self] content in self?.attach(content) }
        model.clipboardPanel.contentDidLoad = { [weak self] content in self?.attach(content) }
        model.sync()
        attach(popover.content)
        popover.didShow = { [weak self] in self?.pushState(to: self?.popover.content) }
        // The Quick Panel builds its page lazily, so join it to the bridge the
        // moment it exists.
        QuickPanelManager.shared.contentDidLoad = { [weak self] content in self?.attach(content) }
    }

    /// Every loaded surface, for events. The Popover and the windows only count
    /// while they are on screen.
    private var surfaces: [WebContent] {
        var result = visibleWindows.map(\.content)
        if popover.isShown { result.append(popover.content) }
        if let quick = QuickPanelManager.shared.webContent { result.append(quick) }
        if let switcher = model?.appSwitcherPanel.webContent { result.append(switcher) }
        if let launcher = model?.launcherPanel.webContent { result.append(launcher) }
        if let clipboard = model?.clipboardPanel.webContent { result.append(clipboard) }
        return result.filter(\.isLoaded)
    }

    private var visibleWindows: [WebWindow] { [mainWindow, permissionsWindow].compactMap { $0 }.filter(\.isVisible) }

    // MARK: Web Window

    /// The window, built on first use and kept for the app's life.
    private func window() -> WebWindow {
        if let mainWindow { return mainWindow }
        let window = WebWindow(page: MainWindow.page, title: MainWindow.title,
                               defaultSize: MainWindow.defaultSize, minimumSize: MainWindow.minimumSize,
                               autosaveName: MainWindow.autosaveName)
        attach(window.content)
        dock.watch(window.window)
        window.visibilityHandler = { [weak self] in self?.dock.refresh() }
        mainWindow = window
        return window
    }

    /// Shows the window, and moves its Sidebar to `route` when it has one.
    func show(route: String? = nil) {
        let window = window()
        window.show()
        if let route, MainWindow.routes.contains(route) {
            window.content.dispatch(event: "navigate", payload: ["route": route])
        }
    }

    /// Opens the window at whatever a page asked for by name: either the window
    /// itself with a route, or one of the three old window names.
    func open(name: String, route: String?) {
        show(route: route ?? MainWindow.route(forName: name))
    }

    /// The standalone Permissions window: the Permissions Page's steps on their
    /// own, for first launch and for a feature that found access missing.
    func showPermissions() {
        if let permissionsWindow { return permissionsWindow.show() }
        let window = WebWindow(page: "permissions", title: "Set Up ArfanMenu3",
                               defaultSize: NSSize(width: 640, height: 760), minimumSize: NSSize(width: 520, height: 520),
                               autosaveName: "Menu3.Permissions")
        attach(window.content)
        dock.watch(window.window)
        window.visibilityHandler = { [weak self, weak window] in
            self?.dock.refresh()
            self?.model?.permissions.setWatching(window?.isVisible == true, source: .window)
        }
        permissionsWindow = window
        window.show()
    }

    func closePermissions() { permissionsWindow?.hide() }

    /// Without a route, the Settings Section opens at the Page it was last on.
    func showSettings(route: String? = nil) { show(route: route ?? "settings") }

    // MARK: Events

    /// Encodes one State Snapshot for every surface rather than once per surface.
    private func encodedState() -> WebContent.EncodedJSON? {
        guard let model, let data = try? StateSnapshot.encoder().encode(StateSnapshot(model: model)),
              let text = String(data: data, encoding: .utf8) else { return nil }
        return WebContent.EncodedJSON(text: text)
    }

    /// Only pages on screen hear of a change. A hidden one is marked, and gets
    /// one fresh State Snapshot as it opens (`WebContent.willShow`).
    func broadcastState() {
        let hidden = ([mainWindow, permissionsWindow].compactMap { $0?.content } + surfaces).filter { !isOnScreen($0) }
        for surface in hidden { surface.needsState = true }
        let targets = surfaces.filter(isOnScreen)
        guard !targets.isEmpty, let state = encodedState() else { return }
        for surface in targets { surface.dispatch(event: "state", payload: state) }
    }

    private func isOnScreen(_ content: WebContent) -> Bool {
        content === popover.content ? popover.isShown : content.host?.isVisible == true
    }

    /// One surface that was skipped while hidden, brought up to date as it opens.
    private func pushState(to content: WebContent?) {
        guard let content, content.isLoaded, let state = encodedState() else { return }
        content.needsState = false
        content.dispatch(event: "state", payload: state)
    }

    func broadcast(event: String, payload: Any) {
        for surface in surfaces { surface.dispatch(event: event, payload: payload) }
    }

    private func attach(_ content: WebContent) {
        content.refreshState = { [weak self, weak content] in self?.pushState(to: content) }
        content.handler = { [weak self] request, source, reply in
            guard let bridge = self?.bridge else { return reply(.failure(BridgeRequestError.unknownType("state"))) }
            bridge.handle(request, from: source, reply: reply)
        }
    }
}
