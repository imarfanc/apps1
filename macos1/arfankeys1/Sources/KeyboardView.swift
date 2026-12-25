import AppKit

/// Draws a layout and turns clicks into key presses. One view draws every key,
/// so a layout of any shape costs the same.
final class KeyboardView: NSView {
    static let padding = NSEdgeInsets(top: 2, left: 8, bottom: 8, right: 8)

    var layout: KeyboardLayout? { didSet { pressed = nil; hovered = nil; icons = [:]; dismissTooltip(); rebuildControls(); needsDisplay = true } }
    var showIconTooltips = true { didSet { if !showIconTooltips { dismissTooltip() } } }
    /// How long the pointer rests on an icon before its tooltip shows.
    var tooltipDelay: TimeInterval = 0.35
    /// Keys held on the physical keyboard, lit like a pressed key.
    var physicalDown: Set<CGKeyCode> = [] { didSet { if physicalDown != oldValue { needsDisplay = true } } }
    var menuProvider: (() -> NSMenu)?
    /// Custom menus must stay above the keyboard's assistive window level.
    var onMenuTracking: ((Bool) -> Void)?
    /// Called on each click of a key, for the key sound.
    var onPress: ((LayoutKey) -> Void)?
    /// Tests can supply controls that never contact another app.
    var makeControl: (SystemControl) -> NSView = { $0.makeView() }
    private var controls: [(LayoutKey, NSView)] = []
    private let engine: KeyboardEngine
    private var icons: [String: NSImage] = [:]
    private var pressed: Int?
    private var hovered: Int? { didSet { if hovered != oldValue { needsDisplay = true } } }
    private var repeatTimer: Timer?
    private var tooltipTimer: Timer?
    private(set) var tooltipIndex: Int?

    init(engine: KeyboardEngine) {
        self.engine = engine
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    // The panel never becomes key, so every click is a first click.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private func rebuildControls() {
        controls.forEach { $0.1.removeFromSuperview() }
        controls = (layout?.keys ?? []).compactMap { key in
            guard let control = key.control else { return nil }
            let view = makeControl(control)
            addSubview(view)
            return (key, view)
        }
        positionControls()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        positionControls()
    }

    private func positionControls() {
        guard keyArea.width > 0, keyArea.height > 0 else { return }
        for (key, view) in controls {
            let cell = cell(for: key)
            if let slider = view as? NSSlider {
                // A cell taller than wide gets an upright slider down its middle.
                let rect = cell.insetBy(dx: 8, dy: 8)
                slider.isVertical = rect.height > rect.width
                slider.frame = slider.isVertical
                    ? NSRect(x: rect.midX - 12, y: rect.minY, width: 24, height: max(1, rect.height))
                    : NSRect(x: rect.minX, y: rect.midY - 12, width: max(1, rect.width), height: 24)
            } else if view is NSButton {
                let rect = cell.insetBy(dx: 3, dy: 3)
                let side = max(1, min(rect.width, rect.height, 40))
                view.frame = NSRect(x: rect.midX - side / 2, y: rect.midY - side / 2, width: side, height: side)
            } else {
                let rect = cell.insetBy(dx: 8, dy: 0)
                view.frame = NSRect(x: rect.minX, y: rect.midY - 12, width: max(1, rect.width), height: 24)
            }
        }
    }

    // MARK: Geometry

    private var keyArea: NSRect {
        let padding = Self.padding
        return NSRect(x: padding.left, y: padding.top, width: bounds.width - padding.left - padding.right,
                      height: bounds.height - padding.top - padding.bottom)
    }

    /// The size of a 1×1 key in points.
    private var unit: CGSize {
        guard let layout, layout.size.width > 0, layout.size.height > 0 else { return .zero }
        return CGSize(width: keyArea.width / layout.size.width, height: keyArea.height / layout.size.height)
    }

    /// The whole cell a key owns, gaps included, so a click between keys still lands.
    private func cell(for key: LayoutKey) -> NSRect {
        let unit = unit, area = keyArea
        return NSRect(x: area.minX + key.frame.minX * unit.width, y: area.minY + key.frame.minY * unit.height,
                      width: key.frame.width * unit.width, height: key.frame.height * unit.height)
    }

    func keyIndex(at point: NSPoint) -> Int? {
        layout?.keys.firstIndex { $0.control == nil && cell(for: $0).contains(point) }
    }

    /// The height that keeps keys square at this width.
    static func height(for layout: KeyboardLayout, width: CGFloat) -> CGFloat {
        let unit = (width - padding.left - padding.right) / layout.size.width
        return (unit * layout.size.height + padding.top + padding.bottom).rounded()
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        effectiveAppearance.performAsCurrentDrawingAppearance { drawKeys(in: dirtyRect) }
    }

    private func drawKeys(in dirtyRect: NSRect) {
        guard let layout else {
            draw("No layouts found", in: bounds, size: 13, weight: .regular, color: .secondaryLabelColor)
            return
        }
        let unit = unit
        let side = min(unit.width, unit.height)
        let gap = min(max(side * 0.085, 2), 7)
        let ink = NSColor.labelColor
        for (index, key) in layout.keys.enumerated() {
            if key.control != nil { continue }
            let rect = backingAlignedRect(cell(for: key).insetBy(dx: gap / 2, dy: gap / 2), options: .alignAllEdgesNearest)
            guard rect.intersects(dirtyRect), rect.width > 1, rect.height > 1 else { continue }
            let isCapsLock = key.modifier == .capsLock
            // Caps Lock is not a held modifier: it gets a light, like the real key.
            let latch = isCapsLock ? .off : key.modifier.map(engine.latch) ?? .off
            let capsOn = isCapsLock && engine.latch(.capsLock) != .off
            let isDown = pressed == index || (key.text == nil && key.chord.isEmpty && key.code.map(physicalDown.contains) == true)
            let iconColor = latch != .off ? (key.iconOnly ? NSColor.controlAccentColor : .white) : ink.withAlphaComponent(0.85)
            let keyIcon = legendIcon(for: key, color: iconColor)
            // Keep a readable, ordinary key if a custom icon cannot load.
            let iconOnly = key.iconOnly && keyIcon != nil
            let radius = min(rect.height * 0.2, side * 0.15, 9)
            let shape = NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: radius, yRadius: radius)
            if latch != .off { NSColor.controlAccentColor.withAlphaComponent(latch == .locked ? 0.95 : 0.6).setFill() } else {
                ink.withAlphaComponent(isDown ? 0.36 : capsOn ? 0.24 : hovered == index ? 0.18 : 0.11).setFill()
            }
            if !iconOnly { shape.fill() }
            if !iconOnly, latch == .off, let tint = key.backgroundTint {
                tint.withAlphaComponent(0.14).setFill()
                shape.fill()
            }
            ink.withAlphaComponent(latch != .off ? 0 : 0.14).setStroke()
            shape.lineWidth = 1
            if !iconOnly { shape.stroke() }
            if latch == .locked {
                // A dot marks a modifier that stays on until tapped again.
                let dot = max(side * 0.07, 3)
                NSColor.white.setFill()
                NSBezierPath(ovalIn: NSRect(x: rect.maxX - dot * 2.2, y: rect.minY + dot * 1.2, width: dot, height: dot)).fill()
            }
            if isCapsLock {
                let light = max(side * 0.085, 3.5)
                let spot = NSRect(x: rect.minX + light * 1.5, y: rect.minY + light * 1.5, width: light, height: light)
                if capsOn {
                    NSColor.systemGreen.withAlphaComponent(0.35).setFill()
                    NSBezierPath(ovalIn: spot.insetBy(dx: -light * 0.5, dy: -light * 0.5)).fill()
                }
                (capsOn ? NSColor.systemGreen : ink.withAlphaComponent(0.22)).setFill()
                NSBezierPath(ovalIn: spot).fill()
            }
            if let icon = keyIcon {
                let hasHint = !iconOnly && key.hint != nil && rect.height >= 26
                let feedback: CGFloat = iconOnly ? (isDown ? 0.9 : hovered == index ? 1.08 : 1) : 1
                let size = min(side * (iconOnly ? 0.56 : 0.42) * key.iconScale, rect.height * (hasHint ? 0.46 : 0.65), rect.width * 0.75) * feedback
                let centreY = hasHint ? rect.minY + rect.height * 0.63 : rect.midY
                let scale = size / max(icon.size.width, icon.size.height, 1)
                let target = NSRect(x: rect.midX - icon.size.width * scale / 2, y: centreY - icon.size.height * scale / 2,
                                    width: icon.size.width * scale, height: icon.size.height * scale)
                icon.draw(in: target, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
                if hasHint, let hint = key.hint {
                    draw(hint, in: NSRect(x: rect.minX, y: rect.minY + rect.height * 0.04, width: rect.width, height: rect.height * 0.3),
                         size: side * 0.16, weight: .regular, color: ink.withAlphaComponent(0.6))
                }
            } else if let app = key.app, key.label == nil, let icon = icon(for: app) {
                let size = min(rect.width, rect.height) * 0.7
                icon.draw(in: NSRect(x: rect.midX - size / 2, y: rect.midY - size / 2, width: size, height: size),
                          from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            } else {
                drawLegend(for: key, in: rect, side: side, lit: latch != .off)
            }
        }
        drawTooltip()
    }

    func tooltipText(for key: LayoutKey) -> String? {
        guard showIconTooltips, key.svg != nil || key.symbol != nil || key.app != nil else { return nil }
        if let text = key.tooltip { return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : text }
        return (key.label ?? key.app ?? engine.legend(for: key).primary) + (key.hint.map { "\n\($0)" } ?? "")
    }

    func tooltipContent(for key: LayoutKey) -> TooltipContent? {
        tooltipText(for: key).map { TooltipContent(text: $0, key: key) { [engine] in engine.legend(for: $0).primary } }
    }

    /// Drawn in the keyboard view, so the bubble never takes focus or intercepts clicks.
    private func drawTooltip() {
        guard let index = tooltipIndex, let key = layout?.keys[index], let content = tooltipContent(for: key) else { return }
        content.draw(near: cell(for: key), in: bounds)
    }

    func hover(at point: NSPoint) {
        let index = keyIndex(at: point)
        guard index != hovered else { return }
        hovered = index
        dismissTooltip()
        guard let index, let key = layout?.keys[index], tooltipText(for: key) != nil else { return }
        guard tooltipDelay > 0 else { showHoveredTooltip(); return }
        let timer = Timer(timeInterval: tooltipDelay, repeats: false) { [weak self] _ in self?.showHoveredTooltip() }
        RunLoop.main.add(timer, forMode: .common)
        tooltipTimer = timer
    }

    func showHoveredTooltip() {
        tooltipTimer?.invalidate()
        tooltipTimer = nil
        guard pressed == nil, let hovered, let key = layout?.keys[hovered], tooltipText(for: key) != nil else { return }
        tooltipIndex = hovered
        needsDisplay = true
    }

    private func dismissTooltip() {
        tooltipTimer?.invalidate()
        tooltipTimer = nil
        tooltipIndex = nil
        needsDisplay = true
    }

    /// Native image decoding keeps SVGs vector-based; invalid icons fall back to the label.
    func legendIcon(for key: LayoutKey, color: NSColor = .labelColor) -> NSImage? {
        guard let rgb = color.usingColorSpace(.deviceRGB) else { return nil }
        let css = String(format: "#%02X%02X%02X", Int((rgb.redComponent * 255).rounded()),
                         Int((rgb.greenComponent * 255).rounded()), Int((rgb.blueComponent * 255).rounded()))
        // Resolve only currentColor; explicit fills and strokes keep their authored colors.
        let svg = key.svg?.replacingOccurrences(of: "currentColor", with: css, options: .caseInsensitive)
        guard let source = svg.map({ "svg:" + $0 }) ?? key.symbol.map({ "symbol:" + $0 }) else { return nil }
        let tints = key.svg == nil || key.tintIcon
        let name = source + (tints ? ":tint:\(css):\(rgb.alphaComponent)" : ":original")
        if let icon = icons[name] { return icon }
        let raw: NSImage?
        if let svg { raw = NSImage(data: Data(svg.utf8)); raw?.isTemplate = false } else {
            raw = key.symbol.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: key.label) }
        }
        guard let raw, raw.size.width > 0, raw.size.height > 0 else { return nil }
        let icon = tints ? NSImage(size: raw.size, flipped: true) { bounds in
            raw.draw(in: bounds, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            color.setFill()
            bounds.fill(using: .sourceIn)
            return true
        } : raw
        icons[name] = icon
        return icon
    }

    private func icon(for app: String) -> NSImage? {
        if let icon = icons[app] { return icon }
        guard let url = AppLocator.url(for: app) else { return nil }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        icons[app] = icon
        return icon
    }

    private func drawLegend(for key: LayoutKey, in rect: NSRect, side: CGFloat, lit: Bool) {
        let legend = engine.legend(for: key)
        guard !legend.primary.isEmpty else { return }
        let isArrow = key.code.map { $0 >= 123 && $0 <= 126 } ?? false
        let scale: CGFloat = isArrow ? 0.2 : legend.primary.count > 1 ? 0.25 : key.isCharacter ? 0.4 : 0.33
        let size = min(side * scale, rect.height * 0.6)
        let color: NSColor = lit ? .white : NSColor.labelColor.withAlphaComponent(key.isCharacter ? 0.95 : 0.78)
        let weight: NSFont.Weight = legend.primary.count > 1 ? .medium : .regular
        if let secondary = legend.secondary, rect.height >= 30 {
            let top = NSRect(x: rect.minX, y: rect.minY + rect.height * 0.08, width: rect.width, height: rect.height * 0.36)
            let bottom = NSRect(x: rect.minX, y: rect.minY + rect.height * 0.38, width: rect.width, height: rect.height * 0.54)
            draw(secondary, in: top, size: size * 0.62, weight: .regular,
                 color: lit ? NSColor.white.withAlphaComponent(0.7) : NSColor.labelColor.withAlphaComponent(0.45))
            draw(legend.primary, in: bottom, size: size * 0.86, weight: weight, color: color)
        } else {
            draw(legend.primary, in: rect, size: size, weight: weight, color: color)
        }
    }

    /// Centres text in a rectangle, shrinking it to fit the width.
    private func draw(_ text: String, in rect: NSRect, size: CGFloat, weight: NSFont.Weight, color: NSColor) {
        var font = NSFont.systemFont(ofSize: max(size, 5), weight: weight)
        var bounds = (text as NSString).size(withAttributes: [.font: font])
        let room = rect.width - 6
        if bounds.width > room, room > 0 {
            font = NSFont.systemFont(ofSize: max(font.pointSize * room / bounds.width, 5), weight: weight)
            bounds = (text as NSString).size(withAttributes: [.font: font])
        }
        (text as NSString).draw(at: NSPoint(x: rect.midX - bounds.width / 2, y: rect.midY - bounds.height / 2),
                                withAttributes: [.font: font, .foregroundColor: color])
    }

    // MARK: Mouse

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self))
    }

    override func mouseMoved(with event: NSEvent) {
        hover(at: convert(event.locationInWindow, from: nil))
    }
    override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }
    override func mouseExited(with event: NSEvent) { hovered = nil; dismissTooltip() }

    override func mouseDown(with event: NSEvent) {
        dismissTooltip()
        guard let index = keyIndex(at: convert(event.locationInWindow, from: nil)), let key = layout?.keys[index] else { return }
        pressed = index
        onPress?(key)
        engine.press(key)
        if key.modifier == nil, key.text == nil, key.app == nil, key.url == nil, key.targetLayout == nil, key.times == 1 { startRepeating() }
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) { endPress() }

    override func rightMouseDown(with event: NSEvent) {
        guard let menu = secondaryClick(at: convert(event.locationInWindow, from: nil), button: 1) else { return }
        onMenuTracking?(true)
        defer { onMenuTracking?(false) }
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }

    override func otherMouseDown(with event: NSEvent) {
        guard event.buttonNumber == 2 else { return }
        _ = secondaryClick(at: convert(event.locationInWindow, from: nil), button: 2)
    }

    /// Alternate clicks are single taps, never held/repeated. Unassigned right clicks keep the app menu.
    @discardableResult
    func secondaryClick(at point: NSPoint, button: Int) -> NSMenu? {
        guard button == 1 || button == 2 else { return nil }
        endPress()
        guard let index = keyIndex(at: point), let key = layout?.keys[index] else {
            return button == 1 ? menuProvider?() : nil
        }
        let action = button == 1 ? key.rightClick : key.middleClick
        switch action {
        case .key(let alternate):
            performAlternate(alternate)
            return nil
        case .menu(let entries):
            let menu = NSMenu(title: key.label ?? engine.legend(for: key).primary)
            menu.autoenablesItems = false
            for entry in entries {
                guard let entry else { menu.addItem(.separator()); continue }
                let title = entry.label ?? entry.app ?? engine.legend(for: entry).primary
                let hint = entry.hint.map { "  \($0)" } ?? ""
                let item = NSMenuItem(title: title + hint, action: #selector(chooseAlternate(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = AlternateMenuAction(entry)
                if let icon = legendIcon(for: entry)?.copy() as? NSImage {
                    icon.size = NSSize(width: 16, height: 16)
                    item.image = icon
                }
                menu.addItem(item)
            }
            if let settings = menuProvider?() {
                // The encompassing context menu owns the level change until all submenus close.
                settings.delegate = nil
                menu.addItem(.separator())
                let item = NSMenuItem(title: "Keyboard", action: nil, keyEquivalent: "")
                item.submenu = settings
                menu.addItem(item)
            }
            return menu
        case nil: return button == 1 ? menuProvider?() : nil
        }
    }

    private final class AlternateMenuAction {
        let key: LayoutKey
        init(_ key: LayoutKey) { self.key = key }
    }

    @objc private func chooseAlternate(_ sender: NSMenuItem) {
        guard let action = sender.representedObject as? AlternateMenuAction else { return }
        // Let menu tracking finish before delivering the shortcut to the focused application.
        DispatchQueue.main.async { [weak self] in self?.performAlternate(action.key) }
    }

    private func performAlternate(_ key: LayoutKey) {
        endPress()
        onPress?(key)
        engine.press(key)
        engine.release()
        needsDisplay = true
    }

    override func viewDidMoveToWindow() {
        if window == nil { endPress() }
    }

    func endPress() {
        dismissTooltip()
        repeatTimer?.invalidate()
        repeatTimer = nil
        engine.release()
        pressed = nil
        needsDisplay = true
    }

    /// Holds like a real key: a pause, then a steady repeat at the system's rates.
    private func startRepeating() {
        repeatTimer?.invalidate()
        let interval = max(NSEvent.keyRepeatInterval, 0.02)
        let timer = Timer(fire: Date(timeIntervalSinceNow: max(NSEvent.keyRepeatDelay, 0.2)), interval: interval,
                          repeats: true) { [weak self] _ in self?.engine.repeatHeld() }
        RunLoop.main.add(timer, forMode: .common)
        repeatTimer = timer
    }
}
