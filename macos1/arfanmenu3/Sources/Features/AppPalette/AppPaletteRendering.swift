import AppKit

/// How App Palette's buttons look, kept apart from where the palette sits and
/// what a button does. A new look is one more renderer and one more
/// `AppPaletteDisplay` case; the panel, the tracker and the settings stay.
@MainActor
protocol AppPaletteRenderer {
    /// The buttons for these actions in a row or a column, with `footer` (the
    /// window count) last when there is one. The view sizes itself: the panel
    /// takes its `fittingSize`. `events` says what each click does.
    func view(for actions: [AppPaletteAction], vertical: Bool, footer: String?, events: AppPaletteEvents) -> NSView
}

/// What the palette's controls report, and with which mouse button.
struct AppPaletteEvents {
    var action: (AppPaletteAction, AppPaletteClick) -> Void
    var count: (AppPaletteClick) -> Void
}

@MainActor
enum AppPaletteRenderers {
    static func renderer(for display: AppPaletteDisplay) -> AppPaletteRenderer {
        switch display {
        case .icons: AppPaletteIconRenderer()
        case .text: AppPaletteTextRenderer(showsIcons: false)
        case .iconsAndText: AppPaletteTextRenderer(showsIcons: true)
        }
    }
}

/// Sizes shared by every renderer, in points. The panel's corner radius is
/// the buttons' plus the padding, so a highlight's corners run parallel to it.
enum AppPaletteMetrics {
    static let padding: CGFloat = 4
    static let spacing: CGFloat = 2
    static let button: CGFloat = 26
    static let symbol: CGFloat = 13
    static let fontSize: CGFloat = 12
    static let countFontSize: CGFloat = 11
    static let buttonRadius: CGFloat = 6
    static let cornerRadius: CGFloat = buttonRadius + padding
    /// Space either side of a title, and between a symbol and its title.
    static let inset: CGFloat = 8
    static let gap: CGFloat = 6
}

/// SF Symbols, square buttons; the title and shortcuts are in the tooltip.
struct AppPaletteIconRenderer: AppPaletteRenderer {
    func view(for actions: [AppPaletteAction], vertical: Bool, footer: String?, events: AppPaletteEvents) -> NSView {
        stack(actions: actions, vertical: vertical, footer: footer, events: events) { action in
            let button = AppPaletteButton(action: action, perform: events.action)
            button.setContent(symbol: symbolImage(for: action), title: nil, centered: true)
            return button
        }
    }
}

/// Titles, with each action's symbol before it when `showsIcons`. A column of
/// them shares the widest one's width, with titles starting at one edge.
struct AppPaletteTextRenderer: AppPaletteRenderer {
    var showsIcons: Bool

    func view(for actions: [AppPaletteAction], vertical: Bool, footer: String?, events: AppPaletteEvents) -> NSView {
        stack(actions: actions, vertical: vertical, footer: footer, events: events) { action in
            let button = AppPaletteButton(action: action, perform: events.action)
            button.setContent(symbol: showsIcons ? symbolImage(for: action) : nil, title: action.title, centered: !vertical)
            return button
        }
    }
}

@MainActor
private func symbolImage(for action: AppPaletteAction) -> NSImage? {
    let configuration = NSImage.SymbolConfiguration(pointSize: AppPaletteMetrics.symbol, weight: .medium)
    return (NSImage(systemSymbolName: action.symbol, accessibilityDescription: action.title)
        ?? NSImage(systemSymbolName: "questionmark.square", accessibilityDescription: action.title))?
        .withSymbolConfiguration(configuration)
}

/// Occupies space, but has no shortcut, accessibility button, tooltip or menu.
final class AppPaletteDecoration: NSView {
    private let divider: Bool
    private let vertical: Bool

    init(kind: AppPaletteAction.Kind, vertical: Bool) {
        divider = kind == .divider
        self.vertical = vertical
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        setAccessibilityElement(false)
        let extent = vertical ? heightAnchor : widthAnchor
        extent.constraint(equalToConstant: divider ? 7 : AppPaletteMetrics.button).isActive = true
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    override func draw(_ dirtyRect: NSRect) {
        guard divider else { return }
        NSColor.separatorColor.setFill()
        let line = vertical ? NSRect(x: 4, y: 3, width: bounds.width - 8, height: 1)
                            : NSRect(x: 3, y: 4, width: 1, height: bounds.height - 8)
        line.fill()
    }
}

@MainActor
private func stack(actions: [AppPaletteAction], vertical: Bool, footer: String?, events: AppPaletteEvents,
                   button: (AppPaletteAction) -> AppPaletteButton) -> NSView {
    var views = actions.map { action -> NSView in
        if action.isButton { return button(action) }
        return AppPaletteDecoration(kind: action.kind, vertical: vertical)
    }
    if let footer {
        // The window count: a click shows the app's next window, a right-click the menu.
        let count = AppPaletteButton(perform: events.count)
        count.setContent(symbol: nil, title: footer, centered: true,
                         font: .monospacedDigitSystemFont(ofSize: AppPaletteMetrics.countFontSize, weight: .semibold), color: .secondaryLabelColor)
        let windows = footer == "1" ? "1 window" : "\(footer) windows"
        count.toolTip = "\(windows)  Click: next window  Right-click: menu"
        count.setAccessibilityLabel(windows)
        views.append(count)
    }
    let stack = NSStackView(views: views)
    stack.orientation = vertical ? .vertical : .horizontal
    // A column's buttons all take its width, so their highlights line up edge to edge.
    stack.alignment = vertical ? .width : .height
    stack.spacing = AppPaletteMetrics.spacing
    stack.edgeInsets = NSEdgeInsets(top: AppPaletteMetrics.padding, left: AppPaletteMetrics.padding,
                                    bottom: AppPaletteMetrics.padding, right: AppPaletteMetrics.padding)
    stack.setHuggingPriority(.required, for: .horizontal)
    stack.setHuggingPriority(.required, for: .vertical)
    return stack
}

/// A borderless button that highlights under the pointer, answers the first
/// click since the palette's panel never becomes key, and reports right and
/// middle clicks as well as left ones.
final class AppPaletteButton: NSButton {
    private let handler: (AppPaletteClick) -> Void
    private var hovering = false { didSet { paint() } }

    /// An action's button: its tooltip names its menu item and every shortcut it sends.
    convenience init(action: AppPaletteAction, perform: @escaping (AppPaletteAction, AppPaletteClick) -> Void) {
        self.init { click in perform(action, click) }
        toolTip = ([("", action.shortcut), ("Right-click: ", action.rightClick), ("Middle-click: ", action.middleClick)] as [(String, KeyShortcut?)])
            .compactMap { label, shortcut in shortcut.map { label + $0.displayName } }
            .reduce(([action.title] + (action.menuPath.map { [$0.joined(separator: " > ")] } ?? [])).joined(separator: "  ")) { $0 + "  " + $1 }
        setAccessibilityLabel(action.title)
    }

    init(perform: @escaping (AppPaletteClick) -> Void) {
        handler = perform
        super.init(frame: .zero)
        isBordered = false
        bezelStyle = .regularSquare
        setButtonType(.momentaryChange)
        contentTintColor = .labelColor
        target = self
        self.action = #selector(clicked)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.cornerRadius = AppPaletteMetrics.buttonRadius
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    @objc private func clicked() { handler(.left) }

    /// Lays out a symbol, a title or both. A symbol is placed by its alignment
    /// rect, as SF Symbols are drawn to be, rather than by its image's box,
    /// which a badge like `.badge.plus` widens to one side. A button is at
    /// least square; a title gets the same inset on both sides.
    func setContent(symbol: NSImage?, title: String?, centered: Bool,
                    font: NSFont = .systemFont(ofSize: AppPaletteMetrics.fontSize, weight: .medium), color: NSColor = .labelColor) {
        self.title = ""
        image = nil
        var parts: [NSView] = []
        if let symbol {
            let view = NSImageView(image: symbol)
            view.contentTintColor = color
            view.setContentHuggingPriority(.required, for: .horizontal)
            parts.append(view)
        }
        if let title {
            let label = NSTextField(labelWithString: title)
            label.font = font
            label.textColor = color
            label.lineBreakMode = .byClipping
            parts.append(label)
        }
        let content = NSStackView(views: parts)
        content.orientation = .horizontal
        content.alignment = .centerY
        content.spacing = AppPaletteMetrics.gap
        // Exactly as wide as the symbol and title, or centring it centres empty space.
        content.setHuggingPriority(.required, for: .horizontal)
        content.setHuggingPriority(.required, for: .vertical)
        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(content)
        let inset = title == nil ? 0 : AppPaletteMetrics.inset
        var constraints = [
            content.centerYAnchor.constraint(equalTo: centerYAnchor),
            heightAnchor.constraint(equalToConstant: AppPaletteMetrics.button),
            widthAnchor.constraint(greaterThanOrEqualToConstant: AppPaletteMetrics.button),
            widthAnchor.constraint(greaterThanOrEqualTo: content.widthAnchor, constant: inset * 2),
        ]
        constraints.append(centered ? content.centerXAnchor.constraint(equalTo: centerXAnchor)
                                    : content.leadingAnchor.constraint(equalTo: leadingAnchor, constant: inset))
        // As narrow as it can be, unless its column is wider.
        let snug = widthAnchor.constraint(equalTo: content.widthAnchor, constant: inset * 2)
        snug.priority = .defaultLow
        constraints.append(snug)
        NSLayoutConstraint.activate(constraints)
    }

    /// The symbol and title inside are part of the button, so a click on them is the button's.
    override func hitTest(_ point: NSPoint) -> NSView? { !isHidden && frame.contains(point) ? self : nil }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func rightMouseDown(with event: NSEvent) { press(.right) }
    override func otherMouseDown(with event: NSEvent) {
        if event.buttonNumber == 2 { press(.middle) } else { super.otherMouseDown(with: event) }
    }
    /// A right or middle click flashes the button as a left click does.
    private func press(_ click: AppPaletteClick) {
        isHighlighted = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in self?.isHighlighted = false }
        handler(click)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }

    override var isHighlighted: Bool { didSet { paint() } }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); paint() }

    /// The highlight is the layer's colour, so the button's cell still draws its title and image.
    private func paint() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = (isHighlighted ? NSColor.labelColor.withAlphaComponent(0.2)
                : hovering ? NSColor.labelColor.withAlphaComponent(0.1) : NSColor.clear).cgColor
        }
    }
}
