import AppKit

/// The center switcher's panel: App Switcher's apps, large, in a row in the
/// middle of the screen with the pointer, the selected one highlighted, and
/// their windows below as previews or a list (`AppSwitcherCenterLayout.Plan`
/// decides which arrangement fits). Native, not a web page, so it is up the
/// moment Tab is pressed. It never becomes key: the Center Engine's tap brings
/// it every key.
@MainActor
final class AppSwitcherCenterPanel {
    /// A click on an icon.
    var chosen: ((SwitcherApp) -> Void)?
    /// A click on a window, from any app.
    var windowChosen: ((SwitcherApp, CenterWindow) -> Void)?
    /// One app's windows, in Window order › Sort windows. Nil hides every window.
    var windowsFor: ((SwitcherApp) -> [CenterWindow])?
    private var panel: CenterPanel?
    private var effect: NSVisualEffectView?
    private var backgroundView: SwitcherBackgroundView?
    private let iconsRow = NSStackView()
    private let nameLabel = NSTextField(labelWithString: "")
    private let previewsScroll = NSScrollView()
    private let previewsRow = NSStackView()
    private var previewsLeading: NSLayoutConstraint?
    private let listScroll = NSScrollView()
    private let listColumn = NSStackView()
    private let caption = NSTextField(labelWithString: "")
    private let strips = NSView()
    private var stripWidth: NSLayoutConstraint?
    private var previewsHeight: NSLayoutConstraint?
    private var listHeight: NSLayoutConstraint?
    private var columns: [CenterAppColumn] = []
    private var items: [CenterWindowItem] = []
    private(set) var apps: [SwitcherApp] = []
    private(set) var selected = 0
    private(set) var plan = AppSwitcherCenterLayout.Plan()
    private var windowSize = 176
    /// ` walks every app's windows, not just the highlighted app's: the setting,
    /// when this opening shows every app's windows.
    private var cyclesEveryApp = false
    /// Each app's windows, by its place in the row, read once per opening.
    private var windowsByApp: [Int: [CenterWindow]] = [:]
    private(set) var selectedWindow: Int?
    var windows: [CenterWindow] { windowsByApp[selected] ?? [] }
    /// Pictures already taken this session, by window server id, and those asked for.
    private var thumbnails: [CGWindowID: CGImage] = [:]
    private var requested: Set<CGWindowID> = []
    /// Pictures asked for in one opening, at most.
    static let thumbnailLimit = 60
    private var generation = 0
    private var releaseTimer: Timer?
    var isOpen: Bool { !apps.isEmpty }
    var selectedApp: SwitcherApp? { apps.indices.contains(selected) ? apps[selected] : nil }

    /// Opens on `selected`. The panel appears after a moment, as ⌘Tab's does, so
    /// a quick tap-and-release switches without a flash. `stillHeld` is polled
    /// while it is open, in case the tap misses the modifier's release.
    func show(apps: [SwitcherApp], selected: Int, configuration: AppSwitcherConfiguration,
              backgroundImage: CGImage?, stillHeld: @escaping () -> Bool, released: @escaping () -> Void) {
        guard !apps.isEmpty else { return }
        if panel == nil { build() }
        guard let panel else { return }
        self.apps = apps
        generation += 1
        thumbnails.removeAll(); requested.removeAll(); windowsByApp.removeAll(); selectedWindow = nil
        style(configuration: configuration, backgroundImage: backgroundImage)
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        let available = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        var settings = configuration
        if windowsFor == nil { settings.centerShowWindows = false }
        plan = AppSwitcherCenterLayout.plan(settings, count: apps.count, available: available.size)
        windowSize = configuration.centerWindowSize
        cyclesEveryApp = configuration.centerCycleAllWindows && plan.showsEveryApp

        columns.forEach { $0.removeFromSuperview() }
        columns = apps.enumerated().map { index, app in
            let column = CenterAppColumn(app: app, iconSize: plan.icon, width: plan.column,
                                         listRows: plan.windows == .columns ? plan.rows : 0)
            column.tile.clicked = { [weak self] in self?.click(index) }
            column.tile.hovered = { [weak self] in self?.select(index) }
            iconsRow.addArrangedSubview(column)
            return column
        }
        iconsRow.spacing = AppSwitcherCenterLayout.spacing
        nameLabel.font = .systemFont(ofSize: max(13, min(20, plan.icon / 6)), weight: .medium)
        nameLabel.isHidden = plan.windows == .columns
        let previews = plan.windows == .previews(all: false) || plan.windows == .previews(all: true)
        previewsScroll.isHidden = !previews
        listScroll.isHidden = plan.windows != .list
        strips.isHidden = previewsScroll.isHidden && listScroll.isHidden
        stripWidth?.constant = plan.stripWidth
        previewsHeight?.constant = previews ? AppSwitcherCenterLayout.previewSize(width: windowSize).height : 0
        listHeight?.constant = CGFloat(plan.windows == .list ? plan.rows : 0) * AppSwitcherCenterLayout.listRowHeight
        self.selected = -1
        select(selected)
        panel.setFrame(CGRect(x: available.midX - plan.size.width / 2, y: available.midY - plan.size.height / 2,
                              width: plan.size.width, height: plan.size.height).integral, display: false)
        let expected = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
            guard let self, self.generation == expected, self.isOpen else { return }
            self.panel?.orderFrontRegardless()
        }
        if plan.showsEveryApp { loadOthers(AppSwitcherCenterWindows.loadOrder(count: apps.count, selected: self.selected).dropFirst(), generation: expected) }
        releaseTimer?.invalidate()
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.generation == expected, self.isOpen else { return }
                if !stillHeld() { released() }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        releaseTimer = timer
    }

    /// Along the app row; leaves the windows.
    /// Along the app row; with `wraps` false it stops at either end.
    func move(by amount: Int, wraps: Bool = true) {
        guard isOpen else { return }
        let next = AppSwitcherCenterOrder.step(selected, by: amount, count: apps.count, wraps: wraps)
        // Held at the end, nothing changes, the window highlight included.
        if wraps || next != selected { select(next) }
    }

    /// Along the selected app's windows.
    func moveWindow(by amount: Int) {
        guard isOpen, plan.windows != .none else { return }
        if cyclesEveryApp { walk(from: selectedWindow, by: amount); return }
        selectWindow(AppSwitcherCenterWindows.step(selectedWindow, by: amount, count: windows.count))
    }

    /// Along every app's windows in row order, highlighting the app the walk
    /// lands in. An app not read yet is read now, so none is skipped.
    private func walk(from window: Int?, by amount: Int) {
        var loaded = false
        let target = AppSwitcherCenterWindows.walk(from: (selected, window), by: amount, appCount: apps.count) { index in
            if self.windowsByApp[index] == nil { self.load(index); loaded = true }
            return self.windowsByApp[index]?.count ?? 0
        }
        guard let target else { return }
        if target.app != selected { select(target.app) } else if loaded { render() }
        selectWindow(target.window)
    }

    /// The front app's focused window, for Tab and Shift-Tab pressed with the
    /// panel closed; none when the windows are hidden or none is focused.
    func highlightFocusedWindow() {
        guard plan.windows != .none else { return }
        selectWindow(windows.firstIndex(where: \.focused))
    }

    /// The window at `index` (kept within the list), for a row shown again after
    /// a window closed; none when the windows are hidden.
    func highlightWindow(at index: Int?) {
        guard plan.windows != .none, let index, !windows.isEmpty else { return }
        selectWindow(min(index, windows.count - 1))
    }

    /// The window after the focused one, for ` pressed with the panel closed.
    func highlightInitialWindow(backwards: Bool) {
        guard plan.windows != .none else { return }
        if cyclesEveryApp { walk(from: windows.firstIndex(where: \.focused), by: backwards ? -1 : 1); return }
        selectWindow(AppSwitcherCenterWindows.initialWindow(windows, backwards: backwards))
    }

    /// Down goes into the windows, up back to the apps.
    func row(down: Bool) {
        guard isOpen, plan.windows != .none else { return }
        if down { if selectedWindow == nil { selectWindow(windows.isEmpty ? nil : 0) } }
        else { selectWindow(nil) }
    }

    /// Closes and returns what was highlighted, if it was open.
    @discardableResult
    func close() -> (app: SwitcherApp, window: CenterWindow?)? {
        let app = selectedApp
        let window = selectedWindow.flatMap { windows.indices.contains($0) ? windows[$0] : nil }
        generation += 1
        releaseTimer?.invalidate(); releaseTimer = nil
        apps = []; windowsByApp = [:]; selectedWindow = nil; thumbnails.removeAll(); requested.removeAll()
        panel?.orderOut(nil)
        columns.forEach { $0.removeFromSuperview() }
        items.forEach { $0.removeFromSuperview() }
        columns = []; items = []
        return app.map { ($0, window) }
    }

    // MARK: Selection

    private func select(_ index: Int) {
        guard apps.indices.contains(index) else { return }
        guard index != selected else { selectWindow(nil); return }
        selected = index
        selectedWindow = nil
        for (i, column) in columns.enumerated() { column.isSelected = i == index }
        nameLabel.stringValue = apps[index].name
        if plan.windows != .none, windowsByApp[index] == nil { load(index) }
        render()
    }

    private func selectWindow(_ index: Int?) {
        selectedWindow = index.flatMap { windows.indices.contains($0) ? $0 : nil }
        var highlighted: CenterWindowItem?
        for item in items {
            item.isHighlighted = item.appIndex == selected && item.windowIndex == selectedWindow
            if item.isHighlighted { highlighted = item }
        }
        if let highlighted { highlighted.scrollToVisible(highlighted.bounds) }
        else if let first = items.first(where: { $0.appIndex == selected }) { first.scrollToVisible(first.bounds) }
    }

    private func click(_ index: Int) {
        guard apps.indices.contains(index) else { return }
        select(index)
        chosen?(apps[index])
    }

    // MARK: Windows

    private func load(_ index: Int) {
        let app = apps[index]
        windowsByApp[index] = app.pid == nil ? [] : windowsFor?(app) ?? []
        requestThumbnails(index)
    }

    /// The other apps' windows, one app per turn of the main run loop, so the
    /// panel is up and keys keep working while they are read. Each read has
    /// Accessibility's short timeout, so a hung app costs at most a moment.
    private func loadOthers(_ order: ArraySlice<Int>, generation expected: Int) {
        guard let next = order.first else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.generation == expected, self.isOpen else { return }
            if self.windowsByApp[next] == nil { self.load(next); self.render() }
            self.loadOthers(order.dropFirst(), generation: expected)
        }
    }

    /// Pictures load in the background, the highlighted app's first; titles
    /// and icons show until they arrive. Never with Text list.
    private func requestThumbnails(_ index: Int) {
        guard case .previews = plan.windows else { return }
        let ids = (windowsByApp[index] ?? []).compactMap { $0.minimized ? nil : $0.windowID }
            .filter { thumbnails[$0] == nil && !requested.contains($0) }
            .prefix(max(0, Self.thumbnailLimit - requested.count))
        guard !ids.isEmpty else { return }
        requested.formUnion(ids)
        let expected = generation
        AppSwitcherCenterWindows.thumbnails(Array(ids), maxSize: AppSwitcherCenterLayout.thumbnailSize(width: windowSize)) { [weak self] id, image in
            guard let self, self.generation == expected else { return }
            self.thumbnails[id] = image
            self.items.first { $0.item.windowID == id }?.thumbnail = image
        }
    }

    /// Lays out every window view from `windowsByApp` for the current plan.
    private func render() {
        items.forEach { $0.removeFromSuperview() }
        items = []
        caption.stringValue = ""
        func make(_ window: CenterWindow, app: Int, index: Int, style: CenterWindowItem.Style) -> CenterWindowItem {
            let item = CenterWindowItem(window: window, style: style, placeholder: columns.indices.contains(app) ? columns[app].tile.icon : nil)
            item.appIndex = app; item.windowIndex = index
            item.emphasized = app == selected
            if let id = window.windowID, let image = thumbnails[id] { item.thumbnail = image }
            item.clicked = { [weak self] in
                guard let self, self.apps.indices.contains(app) else { return }
                self.windowChosen?(self.apps[app], window)
            }
            item.hovered = { [weak self] in if self?.selected == app { self?.selectWindow(index) } }
            items.append(item)
            return item
        }
        let empty = selectedApp?.pid == nil ? "Not open. Let go to open it." : "No open windows"
        switch plan.windows {
        case .none: break
        case .previews(let all):
            let size = AppSwitcherCenterLayout.previewSize(width: windowSize)
            var width: CGFloat = 0
            for app in all ? Array(apps.indices) : [selected] {
                let list = windowsByApp[app] ?? []
                guard !list.isEmpty else { continue }
                // A wider gap between one app's previews and the next app's.
                if width > 0, let last = previewsRow.arrangedSubviews.last { previewsRow.setCustomSpacing(AppSwitcherCenterLayout.groupGap, after: last); width += AppSwitcherCenterLayout.groupGap - AppSwitcherCenterLayout.spacing }
                for (index, window) in list.enumerated() {
                    previewsRow.addArrangedSubview(make(window, app: app, index: index, style: .preview(width: size.width)))
                    width += size.width + AppSwitcherCenterLayout.spacing
                }
            }
            width = max(0, width - AppSwitcherCenterLayout.spacing)
            if items.isEmpty { caption.stringValue = all ? "No open windows" : empty }
            let visible = plan.stripWidth
            previewsLeading?.constant = max(0, (visible - width) / 2)
            previewsScroll.documentView?.setFrameSize(CGSize(width: max(width, visible), height: size.height))
            previewsRow.layoutSubtreeIfNeeded()
        case .list:
            for (index, window) in windows.enumerated() {
                listColumn.addArrangedSubview(make(window, app: selected, index: index, style: .row(width: plan.stripWidth)))
            }
            if windows.isEmpty { caption.stringValue = empty }
            let height = CGFloat(windows.count) * AppSwitcherCenterLayout.listRowHeight
            listScroll.documentView?.setFrameSize(CGSize(width: plan.stripWidth, height: max(height, listHeight?.constant ?? 0)))
            listColumn.layoutSubtreeIfNeeded()
        case .columns:
            for (app, column) in columns.enumerated() {
                let list = windowsByApp[app]
                column.fill(list.map { $0.enumerated().map { make($1, app: app, index: $0, style: .row(width: plan.column)) } },
                            notRunning: apps[app].pid == nil)
            }
        }
        caption.isHidden = caption.stringValue.isEmpty
        if case .columns = plan.windows {} else { (previewsScroll.isHidden ? listScroll : previewsScroll).contentView.scroll(to: .zero) }
        selectWindow(selectedWindow)
    }

    private func style(configuration: AppSwitcherConfiguration, backgroundImage: CGImage?) {
        switch configuration.appearance {
        case .system: panel?.appearance = nil
        case .light: panel?.appearance = NSAppearance(named: .aqua)
        case .dark: panel?.appearance = NSAppearance(named: .darkAqua)
        }
        switch configuration.material {
        case .hud: effect?.material = .hudWindow
        case .sidebar: effect?.material = .sidebar
        case .popover: effect?.material = .popover
        }
        backgroundView?.image = backgroundImage
        backgroundView?.isHidden = configuration.backgroundMode != .image || backgroundImage == nil
    }

    // MARK: Building

    private static func strip(_ scroll: NSScrollView, holding stack: NSStackView, vertical: Bool) -> NSLayoutConstraint {
        stack.orientation = vertical ? .vertical : .horizontal
        stack.alignment = vertical ? .leading : .top
        stack.spacing = vertical ? 0 : AppSwitcherCenterLayout.spacing
        stack.translatesAutoresizingMaskIntoConstraints = false
        // The document is sized by hand in `render`; only the stack inside uses constraints.
        let document = FlippedView(frame: CGRect(x: 0, y: 0, width: 600, height: 100))
        document.addSubview(stack)
        scroll.drawsBackground = false
        scroll.hasHorizontalScroller = false; scroll.hasVerticalScroller = false
        scroll.horizontalScrollElasticity = .none; scroll.verticalScrollElasticity = .none
        scroll.documentView = document
        scroll.translatesAutoresizingMaskIntoConstraints = false
        let leading = stack.leadingAnchor.constraint(equalTo: document.leadingAnchor)
        NSLayoutConstraint.activate([leading, stack.topAnchor.constraint(equalTo: document.topAnchor)])
        return leading
    }

    private func build() {
        let panel = CenterPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .popUpMenu
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isMovable = false
        panel.backgroundColor = .clear; panel.isOpaque = false; panel.hasShadow = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        let effect = makeVibrantBackground(material: .hudWindow)
        effect.wantsLayer = true
        effect.layer?.cornerRadius = 22; effect.layer?.masksToBounds = true
        let background = SwitcherBackgroundView(frame: effect.bounds)
        background.autoresizingMask = [.width, .height]; background.isHidden = true
        effect.addSubview(background)

        iconsRow.orientation = .horizontal
        iconsRow.alignment = .top
        nameLabel.alignment = .center
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.textColor = .labelColor

        // Below the name, one strip at a time: previews scroll sideways, a list
        // scrolls down. Both have a fixed size per opening, so moving between
        // apps never resizes the panel. Every app's list sits in the app columns.
        previewsLeading = Self.strip(previewsScroll, holding: previewsRow, vertical: false)
        _ = Self.strip(listScroll, holding: listColumn, vertical: true)
        strips.translatesAutoresizingMaskIntoConstraints = false
        strips.addSubview(previewsScroll); strips.addSubview(listScroll)
        caption.textColor = .secondaryLabelColor
        caption.font = .systemFont(ofSize: 13)
        caption.alignment = .center
        caption.translatesAutoresizingMaskIntoConstraints = false
        strips.addSubview(caption)
        let width = strips.widthAnchor.constraint(equalToConstant: 600)
        let previewsHeight = previewsScroll.heightAnchor.constraint(equalToConstant: 150)
        let listHeight = listScroll.heightAnchor.constraint(equalToConstant: 0)
        stripWidth = width; self.previewsHeight = previewsHeight; self.listHeight = listHeight
        // The hidden strip's height is set to zero, so the holder hugs the visible one.
        let previewsBottom = strips.bottomAnchor.constraint(greaterThanOrEqualTo: previewsScroll.bottomAnchor)
        let listBottom = strips.bottomAnchor.constraint(greaterThanOrEqualTo: listScroll.bottomAnchor)
        let hug = strips.heightAnchor.constraint(equalToConstant: 0); hug.priority = .defaultLow
        NSLayoutConstraint.activate([
            width, previewsHeight, listHeight, previewsBottom, listBottom, hug,
            previewsScroll.topAnchor.constraint(equalTo: strips.topAnchor), listScroll.topAnchor.constraint(equalTo: strips.topAnchor),
            previewsScroll.leadingAnchor.constraint(equalTo: strips.leadingAnchor), previewsScroll.trailingAnchor.constraint(equalTo: strips.trailingAnchor),
            listScroll.leadingAnchor.constraint(equalTo: strips.leadingAnchor), listScroll.trailingAnchor.constraint(equalTo: strips.trailingAnchor),
            caption.centerXAnchor.constraint(equalTo: strips.centerXAnchor), caption.topAnchor.constraint(equalTo: strips.topAnchor, constant: 8),
        ])

        // Rows from top to bottom: apps (with their own lists in Every app's
        // Text list), the highlighted app's name, then the window strip.
        let column = NSStackView(views: [iconsRow, nameLabel, strips])
        column.orientation = .vertical
        column.alignment = .centerX
        column.spacing = AppSwitcherCenterLayout.rowGap
        column.translatesAutoresizingMaskIntoConstraints = false
        effect.addSubview(column)
        let inset = AppSwitcherCenterLayout.inset
        NSLayoutConstraint.activate([
            column.topAnchor.constraint(equalTo: effect.topAnchor, constant: inset),
            column.centerXAnchor.constraint(equalTo: effect.centerXAnchor),
            nameLabel.widthAnchor.constraint(lessThanOrEqualTo: effect.widthAnchor, constant: -2 * inset),
            nameLabel.heightAnchor.constraint(equalToConstant: AppSwitcherCenterLayout.labelHeight),
        ])
        panel.contentView = effect
        self.panel = panel; self.effect = effect; backgroundView = background
    }
}

/// Pure sizes and the choice of arrangement, shared by the panel and the self-test.
enum AppSwitcherCenterLayout {
    static let tilePadding: CGFloat = 12
    static let spacing: CGFloat = 8
    static let groupGap: CGFloat = 24
    static let inset: CGFloat = 20
    static let rowGap: CGFloat = 10
    static let labelHeight: CGFloat = 24
    static let minimumIcon: CGFloat = 24
    static let listRowHeight: CGFloat = 22
    /// Rows the highlighted app's Text list shows before it scrolls.
    static let listRows = 8
    /// Rows each app's column shows in Every app's Text list, before "+N more".
    static let columnRows = 6
    static let columnHeaderHeight: CGFloat = 20
    static let moreHeight: CGFloat = 16
    /// An app's column is this wide when there is room, and never narrower than
    /// `minimumColumn`; narrower than that, the list is the highlighted app's only.
    static let preferredColumn: CGFloat = 170
    static let minimumColumn: CGFloat = 100
    static let minimumListWidth: CGFloat = 360

    enum Windows: Equatable {
        case none
        /// One row of previews; with `all`, every app's, grouped by app.
        case previews(all: Bool)
        /// The highlighted app's names, under its name.
        case list
        /// Each app's names in a column under its own icon.
        case columns
    }

    struct Plan: Equatable {
        var icon: CGFloat = 96
        /// Width of one app's place in the row.
        var column: CGFloat = 120
        var windows: Windows = .none
        /// List rows shown: for `.list` before scrolling, for `.columns` per app.
        var rows = 0
        /// Width of the window strip under the name.
        var stripWidth: CGFloat = 0
        var size: CGSize = .zero
        var showsEveryApp: Bool { windows == .columns || windows == .previews(all: true) }
    }

    /// A preview's thumbnail is two thirds as tall as it is wide.
    static func thumbnailSize(width: Int) -> CGSize {
        let inner = CGFloat(width) - 16
        return CGSize(width: inner, height: (inner * 0.65).rounded())
    }
    /// The thumbnail with padding and two lines of title under it.
    static func previewSize(width: Int) -> CGSize {
        CGSize(width: CGFloat(width), height: thumbnailSize(width: width).height + 44)
    }

    /// The chosen size, or smaller when that many apps would not fit across the screen.
    static func iconSize(preferred: Int, count: Int, availableWidth: CGFloat) -> CGFloat {
        let n = CGFloat(max(1, count))
        let room = availableWidth - 80 - 2 * inset - (n - 1) * spacing
        let fit = (room / n - 2 * tilePadding).rounded(.down)
        return max(minimumIcon, min(CGFloat(preferred), fit))
    }

    /// How the windows are arranged in a screen of `available` size. Every
    /// app's Text list needs a column of at least `minimumColumn` per app and
    /// two rows; when that does not fit, this opening shows the highlighted
    /// app's list instead. Every app's previews always fit: one scrolling row.
    static func plan(_ c: AppSwitcherConfiguration, count: Int, available: CGSize) -> Plan {
        let icon = iconSize(preferred: c.centerIconSize, count: count, availableWidth: available.width)
        let tile = icon + 2 * tilePadding
        let n = CGFloat(max(1, count))
        let maxWidth = available.width - 80 - 2 * inset
        let maxHeight = available.height - 80 - 2 * inset
        let iconsWidth = max(n * tile + (n - 1) * spacing, 180)
        func plan(_ windows: Windows, column: CGFloat = tile, rows: Int = 0, width: CGFloat, below: CGFloat) -> Plan {
            Plan(icon: icon, column: column, windows: windows, rows: rows, stripWidth: width,
                 size: CGSize(width: width + 2 * inset, height: 2 * inset + below))
        }
        let named = tile + rowGap + labelHeight
        guard c.centerShowWindows else { return plan(.none, width: iconsWidth, below: named) }
        if c.centerWindowStyle == .list, c.centerWindowScope == .all {
            let column = max(tile, min(preferredColumn, ((maxWidth - (n - 1) * spacing) / n).rounded(.down)))
            let fixed = tile + rowGap + columnHeaderHeight + moreHeight
            let rows = min(columnRows, Int(((maxHeight - fixed) / listRowHeight).rounded(.down)))
            let width = n * column + (n - 1) * spacing
            if column >= minimumColumn, width <= maxWidth, rows >= 2 {
                return plan(.columns, column: column, rows: rows, width: max(width, 180), below: fixed + CGFloat(rows) * listRowHeight)
            }
        }
        if c.centerWindowStyle == .list {
            let rows = max(2, min(listRows, Int(((maxHeight - named - rowGap) / listRowHeight).rounded(.down))))
            let width = max(iconsWidth, min(minimumListWidth, maxWidth))
            return plan(.list, rows: rows, width: width, below: named + rowGap + CGFloat(rows) * listRowHeight)
        }
        let preview = previewSize(width: c.centerWindowSize)
        let width = max(iconsWidth, min(3 * preview.width + 2 * spacing, maxWidth))
        return plan(.previews(all: c.centerWindowScope == .all), width: width, below: named + rowGap + preview.height)
    }
}

private final class CenterPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

/// One app's place in the row: its icon and, in Every app's Text list, its
/// name and windows in a column underneath.
private final class CenterAppColumn: NSStackView {
    let tile: CenterTile
    private let header = NSTextField(labelWithString: "")
    private let scroll = NSScrollView()
    private let rows = NSStackView()
    private let more = NSTextField(labelWithString: "")
    private let visibleRows: Int
    private let width: CGFloat
    var isSelected = false {
        didSet {
            tile.isSelected = isSelected
            header.font = .systemFont(ofSize: 12, weight: isSelected ? .semibold : .regular)
            header.textColor = isSelected ? .labelColor : .secondaryLabelColor
        }
    }

    init(app: SwitcherApp, iconSize: CGFloat, width: CGFloat, listRows: Int) {
        tile = CenterTile(app: app, iconSize: iconSize)
        visibleRows = listRows
        self.width = width
        super.init(frame: .zero)
        orientation = .vertical
        alignment = .centerX
        spacing = 0
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: width).isActive = true
        addArrangedSubview(tile)
        guard listRows > 0 else { return }
        setCustomSpacing(AppSwitcherCenterLayout.rowGap, after: tile)
        header.stringValue = app.name
        header.alignment = .center
        header.lineBreakMode = .byTruncatingTail
        header.font = .systemFont(ofSize: 12)
        header.textColor = .secondaryLabelColor
        header.translatesAutoresizingMaskIntoConstraints = false
        rows.orientation = .vertical; rows.alignment = .leading; rows.spacing = 0
        rows.translatesAutoresizingMaskIntoConstraints = false
        let document = FlippedView(frame: CGRect(x: 0, y: 0, width: width, height: 0))
        document.addSubview(rows)
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = false; scroll.hasHorizontalScroller = false
        scroll.verticalScrollElasticity = .none
        scroll.documentView = document
        scroll.translatesAutoresizingMaskIntoConstraints = false
        more.font = .systemFont(ofSize: 11)
        more.textColor = .tertiaryLabelColor
        more.alignment = .center
        more.translatesAutoresizingMaskIntoConstraints = false
        for view in [header, scroll, more] as [NSView] { addArrangedSubview(view) }
        NSLayoutConstraint.activate([
            header.widthAnchor.constraint(equalToConstant: width), header.heightAnchor.constraint(equalToConstant: AppSwitcherCenterLayout.columnHeaderHeight),
            scroll.widthAnchor.constraint(equalToConstant: width),
            scroll.heightAnchor.constraint(equalToConstant: CGFloat(listRows) * AppSwitcherCenterLayout.listRowHeight),
            more.widthAnchor.constraint(equalToConstant: width), more.heightAnchor.constraint(equalToConstant: AppSwitcherCenterLayout.moreHeight),
            rows.leadingAnchor.constraint(equalTo: document.leadingAnchor), rows.topAnchor.constraint(equalTo: document.topAnchor),
        ])
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    /// Nil means not read yet. Rows past the visible ones scroll (the
    /// highlighted app's, as ` moves) and are counted in "+N more".
    func fill(_ items: [CenterWindowItem]?, notRunning: Bool) {
        guard visibleRows > 0 else { return }
        rows.arrangedSubviews.forEach { $0.removeFromSuperview() }
        items?.forEach { rows.addArrangedSubview($0) }
        let count = items?.count ?? 0
        more.stringValue = items == nil ? "…" : count == 0 ? (notRunning ? "Not open" : "No windows")
            : count > visibleRows ? "+\(count - visibleRows) more" : ""
        scroll.documentView?.setFrameSize(CGSize(width: width, height: CGFloat(count) * AppSwitcherCenterLayout.listRowHeight))
        rows.layoutSubtreeIfNeeded()
        scroll.contentView.scroll(to: .zero)
    }
}

/// One app: its icon on a rounded highlight when selected, dimmed when hidden.
private final class CenterTile: NSView {
    var clicked: (() -> Void)?
    var hovered: (() -> Void)?
    var isSelected = false { didSet { if isSelected != oldValue { needsDisplay = true } } }
    let icon: NSImage?
    private let side: CGFloat

    init(app: SwitcherApp, iconSize: CGFloat) {
        side = iconSize + 2 * AppSwitcherCenterLayout.tilePadding
        icon = app.pid.flatMap { NSRunningApplication(processIdentifier: $0)?.icon }
            ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleID).map { NSWorkspace.shared.icon(forFile: $0.path) }
        super.init(frame: CGRect(x: 0, y: 0, width: side, height: side))
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: side).isActive = true
        heightAnchor.constraint(equalToConstant: side).isActive = true
        let image = NSImageView(frame: bounds.insetBy(dx: AppSwitcherCenterLayout.tilePadding, dy: AppSwitcherCenterLayout.tilePadding))
        image.image = icon
        image.imageScaling = .scaleProportionallyUpOrDown
        image.alphaValue = app.hidden || app.pid == nil ? 0.5 : 1
        addSubview(image)
        toolTip = app.name
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self, userInfo: nil))
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    override func draw(_ dirtyRect: NSRect) {
        guard isSelected else { return }
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 2), xRadius: 14, yRadius: 14)
        NSColor.labelColor.withAlphaComponent(0.18).setFill()
        path.fill()
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    // Moving, not entering: the panel can open under a still pointer.
    override func mouseMoved(with event: NSEvent) { if !isSelected { hovered?() } }
    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) {
        if bounds.contains(convert(event.locationInWindow, from: nil)) { clicked?() }
    }
}

/// One window, as a preview (its picture, or the app's icon until one arrives
/// or without Screen Recording permission, over its title) or as a list row
/// (its title only). Minimized ones are dimmed and say so; other apps' windows
/// are dimmed in Every app.
private final class CenterWindowItem: NSView {
    enum Style { case preview(width: CGFloat), row(width: CGFloat) }
    var clicked: (() -> Void)?
    var hovered: (() -> Void)?
    let item: CenterWindow
    var appIndex = 0
    var windowIndex = 0
    var isHighlighted = false { didSet { if isHighlighted != oldValue { needsDisplay = true } } }
    var emphasized = true { didSet { alphaValue = emphasized ? 1 : 0.55 } }
    var thumbnail: CGImage? {
        didSet {
            guard let thumbnail, let pictureFrame else { return }
            picture.image = NSImage(cgImage: thumbnail, size: .zero)
            picture.frame = pictureFrame
        }
    }
    private let picture = NSImageView()
    private var pictureFrame: CGRect?
    private let isRow: Bool

    init(window: CenterWindow, style: Style, placeholder: NSImage?) {
        self.item = window
        let size: CGSize
        switch style {
        case .preview(let width): size = AppSwitcherCenterLayout.previewSize(width: Int(width)); isRow = false
        case .row(let width): size = CGSize(width: width, height: AppSwitcherCenterLayout.listRowHeight); isRow = true
        }
        super.init(frame: CGRect(origin: .zero, size: size))
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: size.width).isActive = true
        heightAnchor.constraint(equalToConstant: size.height).isActive = true
        let text = window.minimized ? "Minimized · " + window.title : window.title
        let title = NSTextField(labelWithString: text)
        title.textColor = window.minimized ? .secondaryLabelColor : .labelColor
        title.lineBreakMode = .byTruncatingTail
        if isRow {
            title.font = .systemFont(ofSize: 12)
            title.frame = CGRect(x: 8, y: 3, width: size.width - 16, height: 16)
        } else {
            let thumb = AppSwitcherCenterLayout.thumbnailSize(width: Int(size.width))
            let frame = CGRect(x: 8, y: 36, width: thumb.width, height: thumb.height)
            pictureFrame = frame
            picture.image = placeholder
            picture.imageScaling = .scaleProportionallyUpOrDown
            // The placeholder icon sits small in the middle of the picture's place.
            let side = min(48, thumb.height * 0.6)
            picture.frame = CGRect(x: frame.midX - side / 2, y: frame.midY - side / 2, width: side, height: side)
            picture.alphaValue = window.minimized ? 0.5 : 1
            addSubview(picture)
            title.font = .systemFont(ofSize: 12)
            title.alignment = .center
            title.maximumNumberOfLines = 2
            title.cell?.wraps = true
            title.frame = CGRect(x: 6, y: 2, width: size.width - 12, height: 32)
        }
        addSubview(title)
        toolTip = window.title
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self, userInfo: nil))
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    override func draw(_ dirtyRect: NSRect) {
        guard isHighlighted || !isRow else { return }
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: isRow ? 6 : 10, yRadius: isRow ? 6 : 10)
        NSColor.labelColor.withAlphaComponent(isHighlighted ? 0.2 : 0.06).setFill()
        path.fill()
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseMoved(with event: NSEvent) { if !isHighlighted { hovered?() } }
    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) {
        if bounds.contains(convert(event.locationInWindow, from: nil)) { clicked?() }
    }
}
