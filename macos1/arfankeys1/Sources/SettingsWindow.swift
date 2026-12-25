import AppKit
import ServiceManagement
import UniformTypeIdentifiers

/// A button that records the next key chord typed while it is armed.
final class ShortcutRecorder: NSButton {
    var hotkey: Hotkey? { didSet { updateTitle() } }
    var translator: KeyTranslator?
    var onChange: ((Hotkey?) -> Void)?
    /// Reports arming and disarming, so the live shortcut can be paused meanwhile.
    var onRecording: ((Bool) -> Void)?
    private var monitor: Any?

    var isRecording: Bool { monitor != nil }

    override init(frame: NSRect) {
        super.init(frame: frame)
        bezelStyle = .rounded
        target = self
        action = #selector(clicked)
        updateTitle()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    deinit {
        if let monitor { NSEvent.removeMonitor(monitor) }
    }

    @objc private func clicked() { isRecording ? stop() : start() }

    private func start() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.window === self.window else { return event }
            let flags = event.modifierFlags.intersection(Hotkey.allowed)
            if event.keyCode == 53, flags.isEmpty {
                self.stop()
                return nil
            }
            let candidate = Hotkey(keyCode: event.keyCode, flags: flags)
            guard candidate.isValid else {
                NSSound.beep()
                return nil
            }
            self.hotkey = candidate
            self.stop()
            self.onChange?(candidate)
            return nil
        }
        updateTitle()
        onRecording?(true)
    }

    func stop() {
        guard let monitor else { return }
        NSEvent.removeMonitor(monitor)
        self.monitor = nil
        updateTitle()
        onRecording?(false)
    }

    private func updateTitle() {
        title = isRecording ? "Type a shortcut…" : hotkey?.displayName(translator: translator) ?? "Record Shortcut"
    }
}

/// A small drawing of a screen whose four corners switch on and off.
final class CornerPicker: NSView {
    var corners: Set<ScreenCorner> = [] { didSet { needsDisplay = true } }
    var onChange: ((Set<ScreenCorner>) -> Void)?

    override var intrinsicContentSize: NSSize { NSSize(width: 168, height: 104) }
    override var isFlipped: Bool { true }

    private func rect(for corner: ScreenCorner) -> NSRect {
        let side: CGFloat = 30
        let left = corner == .topLeft || corner == .bottomLeft, top = corner == .topLeft || corner == .topRight
        return NSRect(x: left ? 0 : bounds.width - side, y: top ? 0 : bounds.height - side, width: side, height: side)
    }

    override func draw(_ dirtyRect: NSRect) {
        let screen = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 8, yRadius: 8)
        NSColor.labelColor.withAlphaComponent(0.06).setFill()
        screen.fill()
        NSColor.labelColor.withAlphaComponent(0.25).setStroke()
        screen.stroke()
        for corner in ScreenCorner.allCases {
            let on = corners.contains(corner)
            let spot = NSBezierPath(roundedRect: rect(for: corner).insetBy(dx: 5, dy: 5), xRadius: 5, yRadius: 5)
            (on ? NSColor.controlAccentColor : NSColor.labelColor.withAlphaComponent(0.14)).setFill()
            spot.fill()
        }
        let text = corners.isEmpty ? "Click a corner" : "\(corners.count) on"
        let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor]
        let size = (text as NSString).size(withAttributes: attributes)
        (text as NSString).draw(at: NSPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2), withAttributes: attributes)
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard let corner = ScreenCorner.allCases.first(where: { rect(for: $0).contains(point) }) else { return }
        corners.formSymmetricDifference([corner])
        onChange?(corners)
    }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityLabel() -> String? {
        "Hot corners: " + (corners.isEmpty ? "none" : corners.map(\.title).sorted().joined(separator: ", "))
    }
}

final class SettingsWindowController: NSObject, NSWindowDelegate, NSTextFieldDelegate {
    var onReloadLayouts: (() -> Void)?
    var onRecording: ((Bool) -> Void)?
    var onPermissionRequest: (() -> Void)?
    /// Called after an API key was saved or removed.
    var onKeyChange: ((PredictionProvider) -> Void)?
    /// Sends one real request to the chosen provider and reports how long it took, or what went wrong.
    var onTest: ((@escaping (Result<TimeInterval, PredictionError>) -> Void) -> Void)?
    /// Asks the app to call `refresh` again.
    var onRefresh: (() -> Void)?
    var onFocusChange: ((Bool) -> Void)?
    var onLearningChange: (() -> Void)?
    private let learningView: AdvancedLearningView

    /// How the last test of a provider went.
    private enum KeyCheck: Equatable { case testing, works(TimeInterval), failed(String) }
    private var checks: [PredictionProvider: KeyCheck] = [:]
    /// Read once per provider; View Key reuses this cache without another Keychain query.
    /// The inner nil means "looked, and there is none". Never written to defaults.
    private var savedKeys: [PredictionProvider: String?] = [:]
    var onKeyLoaded: ((PredictionProvider, String) -> Void)?
    private var displayedProvider: PredictionProvider?

    private let settings: Settings
    private let keys: KeyStore
    private let store: LayoutStore
    let window: NSWindow
    private let layoutPopup = NSPopUpButton()
    private let problemsLabel = NSTextField(wrappingLabelWithString: "")
    private let appearancePopup = NSPopUpButton()
    private let opacitySlider = NSSlider(value: 1, minValue: 0.3, maxValue: 1, target: nil, action: nil)
    private let opacityLabel = NSTextField(labelWithString: "100%")
    private let showAtLaunch = NSButton(checkboxWithTitle: "Show the keyboard when ArfanKeys1 opens", target: nil, action: nil)
    private let openAtLogin = NSButton(checkboxWithTitle: "Open ArfanKeys1 at login", target: nil, action: nil)
    private let highlight = NSButton(checkboxWithTitle: "Light up keys pressed on the physical keyboard", target: nil, action: nil)
    private let keySounds = NSButton(checkboxWithTitle: "Play a sound when a key is pressed", target: nil, action: nil)
    let iconTooltips = NSButton(checkboxWithTitle: "Show tooltips when hovering over icons", target: nil, action: nil)
    private let aboveLaunchers = NSButton(checkboxWithTitle: "Keep keyboard above launchers and floating apps", target: nil, action: nil)
    private let suggestions = NSButton(checkboxWithTitle: "Suggest words above the keys", target: nil, action: nil)
    private let smartPunctuation = NSButton(checkboxWithTitle: "Move the space before . , ; : ! ? to after it", target: nil, action: nil)
    private let exportButton = NSButton(title: "Export…", target: nil, action: nil)
    private let providerPopup = NSPopUpButton()
    private let keyField = NSSecureTextField()
    private let saveKeyButton = NSButton(title: "Save", target: nil, action: nil)
    private let removeKeyButton = NSButton(title: "Remove", target: nil, action: nil)
    private let testButton = NSButton(title: "Test", target: nil, action: nil)
    let viewKeyButton = NSButton(title: "View Key", target: nil, action: nil)
    let revealedKeyField = NSTextField(wrappingLabelWithString: "")
    private var revealedKeyRow: NSGridRow?
    private let keyIcon = NSImageView()
    private let keyLabel = NSTextField(labelWithString: "")
    private let nextWord = NSButton(checkboxWithTitle: "Predict the next word", target: nil, action: nil)
    private let currentWord = NSButton(checkboxWithTitle: "Predict the word being typed, after each letter", target: nil, action: nil)
    private let readText = NSButton(checkboxWithTitle: "Read the text before the cursor from the app in front", target: nil, action: nil)
    private let spellingToo = NSButton(checkboxWithTitle: "Show macOS spelling suggestions too", target: nil, action: nil)
    let ownLine = NSButton(checkboxWithTitle: "Show AI suggestions on their own line", target: nil, action: nil)
    private var keyStateRow: NSGridRow?
    private let providerNote = NSTextField(wrappingLabelWithString: "")
    private let providerStatus = NSTextField(wrappingLabelWithString: "")
    private var keyRow: NSGridRow?
    private let paneSwitch = NSSegmentedControl(labels: ["General", "Suggestions", "Show & Hide", "Advanced"], trackingMode: .selectOne,
                                                target: nil, action: nil)
    private var panes: [NSView] = []
    private var providerStatusRow: NSGridRow?

    /// What the usage table shows, for the chosen provider.
    struct Usage {
        var session = PredictionUsage()
        var total = PredictionUsage()
        var lastLatency: TimeInterval?
        var lastCount: Int?
    }
    /// The table's number cells: one row each for requests, answers and both token counts; this session, then all time.
    private var usageCells: [[NSTextField]] = []
    private let lastAnswer = NSTextField(labelWithString: "")
    private var usageRow: NSGridRow?
    private var tokenRows: [NSGridRow] = []
    private let recorder = ShortcutRecorder(frame: .zero)
    private let clearButton = NSButton(title: "Clear", target: nil, action: nil)
    private let shortcutNote = NSTextField(wrappingLabelWithString: "")
    private let cornerPicker = CornerPicker()
    private let delayPopup = NSPopUpButton()
    let tooltipDelayPopup = NSPopUpButton()
    private let permissionLabel = NSTextField(labelWithString: "")
    private let permissionButton = NSButton(title: "Open Accessibility Settings…", target: nil, action: nil)
    /// Rows that only exist while there is something to say, so they leave no gap otherwise.
    private var problemsRow: NSGridRow?
    private var permissionRow: NSGridRow?

    init(settings: Settings, store: LayoutStore, translator: KeyTranslator, keys: KeyStore, vocabulary: LearnedVocabulary = LearnedVocabulary(url: nil)) {
        self.settings = settings
        self.store = store
        self.keys = keys
        learningView = AdvancedLearningView(settings: settings, vocabulary: vocabulary)
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 400),
                          styleMask: [.titled, .closable], backing: .buffered, defer: true)
        super.init()
        learningView.onChange = { [weak self] in self?.onLearningChange?() }
        learningView.onResize = { [weak self] in self?.fitWindow() }
        window.title = "ArfanKeys1 Settings"
        window.isReleasedWhenClosed = false
        window.delegate = self
        recorder.translator = translator
        keyField.delegate = self

        let reload = NSButton(title: "Reload", target: self, action: #selector(reloadLayouts))
        let folder = NSButton(title: "Open Folder", target: self, action: #selector(openLayoutsFolder))
        for (control, action) in [(layoutPopup, #selector(layoutChanged)), (appearancePopup, #selector(appearanceChanged)),
                                  (opacitySlider, #selector(opacityChanged)), (showAtLaunch, #selector(showAtLaunchChanged)),
                                  (openAtLogin, #selector(openAtLoginChanged)), (highlight, #selector(highlightChanged)),
                                  (keySounds, #selector(keySoundsChanged)), (suggestions, #selector(suggestionsChanged)),
                                  (iconTooltips, #selector(iconTooltipsChanged)), (viewKeyButton, #selector(toggleKeyVisibility)),
                                  (aboveLaunchers, #selector(aboveLaunchersChanged)),
                                  (smartPunctuation, #selector(smartPunctuationChanged)),
                                  (exportButton, #selector(exportLayout)), (providerPopup, #selector(providerChanged)),
                                  (keyField, #selector(saveKey)), (saveKeyButton, #selector(saveKey)),
                                  (removeKeyButton, #selector(removeKey)), (testButton, #selector(testProvider)),
                                  (nextWord, #selector(nextWordChanged)), (spellingToo, #selector(spellingTooChanged)),
                                  (currentWord, #selector(currentWordChanged)), (readText, #selector(readTextChanged)),
                                  (ownLine, #selector(ownLineChanged)),
                                  (clearButton, #selector(clearShortcut)), (delayPopup, #selector(delayChanged)),
                                  (tooltipDelayPopup, #selector(tooltipDelayChanged)),
                                  (permissionButton, #selector(requestPermission))] as [(NSControl, Selector)] {
            control.target = self
            control.action = action
        }
        appearancePopup.addItems(withTitles: PanelAppearance.allCases.map(\.title))
        delayPopup.addItems(withTitles: Settings.cornerDelays.map { $0 == 0 ? "Right away" : "After \($0.formatted()) s" })
        tooltipDelayPopup.addItems(withTitles: Settings.tooltipDelays.map { $0 == 0 ? "Right away" : "After \($0.formatted()) s" })
        opacitySlider.widthAnchor.constraint(equalToConstant: 180).isActive = true
        opacityLabel.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        providerPopup.addItems(withTitles: PredictionProvider.allCases.map { provider in
            provider.company.map { "\(provider.title) (\($0))" } ?? provider.title
        })
        keyField.widthAnchor.constraint(equalToConstant: 190).isActive = true
        viewKeyButton.toolTip = "View or hide the saved API key"
        revealedKeyField.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        revealedKeyField.isSelectable = true
        revealedKeyField.lineBreakMode = .byCharWrapping
        revealedKeyField.preferredMaxLayoutWidth = 350
        revealedKeyField.widthAnchor.constraint(equalToConstant: 350).isActive = true
        revealedKeyField.setAccessibilityLabel("Saved API key")
        providerNote.textColor = .secondaryLabelColor
        providerStatus.textColor = .systemRed
        problemsLabel.textColor = .systemRed
        for note in [problemsLabel, shortcutNote, providerNote, providerStatus] {
            note.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            note.preferredMaxLayoutWidth = 350
        }
        recorder.onChange = { [weak self] in self?.settings.hotkey = $0 }
        recorder.onRecording = { [weak self] in self?.onRecording?($0) }
        cornerPicker.onChange = { [weak self] in self?.settings.hotCorners = $0 }

        let cornerNote = Self.note("Move the pointer into a chosen corner to show or hide the keyboard. A corner that macOS Hot Corners also uses does both.")
        let layoutNote = Self.note("Layouts are JSON files. Export gives you a copy of this one to edit; copies kept in the folder join the list. README.md has the format.")
        let general = Self.grid([
            [Self.label("Layout:"), layoutPopup],
            [NSGridCell.emptyContentView, Self.row(exportButton, folder, reload)],
            [NSGridCell.emptyContentView, layoutNote],
            [NSGridCell.emptyContentView, problemsLabel],
            [Self.label("Appearance:"), appearancePopup],
            [Self.label("Opacity:"), Self.row(opacitySlider, opacityLabel)],
            [Self.label("Options:"), showAtLaunch],
            [NSGridCell.emptyContentView, openAtLogin],
            [NSGridCell.emptyContentView, keySounds],
            [NSGridCell.emptyContentView, highlight],
            [NSGridCell.emptyContentView, iconTooltips],
            [NSGridCell.emptyContentView, Self.row(NSTextField(labelWithString: "Tooltip delay:"), tooltipDelayPopup)],
            [NSGridCell.emptyContentView, aboveLaunchers],
            [Self.separator()],
            [Self.label("Typing:"), smartPunctuation],
            [NSGridCell.emptyContentView, permissionLabel],
            [NSGridCell.emptyContentView, permissionButton],
        ])
        let words = Self.grid([
            [Self.label("Suggestions:"), suggestions],
            [Self.separator()],
            [Self.label("AI suggestions:"), providerPopup],
            [NSGridCell.emptyContentView, ownLine],
            [NSGridCell.emptyContentView, currentWord],
            [NSGridCell.emptyContentView, nextWord],
            [NSGridCell.emptyContentView, spellingToo],
            [NSGridCell.emptyContentView, readText],
            [Self.label("API key:"), Self.row(keyField, saveKeyButton, viewKeyButton)],
            [NSGridCell.emptyContentView, Self.row(keyIcon, keyLabel, testButton, removeKeyButton)],
            [Self.label("Saved key:"), revealedKeyField],
            [NSGridCell.emptyContentView, providerNote],
            [NSGridCell.emptyContentView, providerStatus],
            [Self.label("Usage:"), makeUsageTable()],
        ])
        let showing = Self.grid([
            [Self.label("Shortcut:"), Self.row(recorder, clearButton)],
            [NSGridCell.emptyContentView, shortcutNote],
            [Self.label("Hot corners:"), cornerPicker],
            [NSGridCell.emptyContentView, cornerNote],
            [Self.label("Corner delay:"), delayPopup],
        ])
        problemsRow = general.cell(for: problemsLabel)?.row
        permissionRow = general.cell(for: permissionButton)?.row
        keyRow = words.cell(for: keyField.superview ?? keyField)?.row
        providerStatusRow = words.cell(for: providerStatus)?.row
        usageRow = words.row(at: words.numberOfRows - 1)
        keyStateRow = words.cell(for: keyIcon.superview ?? keyIcon)?.row
        revealedKeyRow = words.cell(for: revealedKeyField)?.row
        revealedKeyRow?.isHidden = true
        keyLabel.font = .monospacedSystemFont(ofSize: NSFont.systemFontSize - 1, weight: .regular)
        keyLabel.lineBreakMode = .byTruncatingTail
        keyLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        // The picker is a drawing with no text baseline; pin it and its label to the top instead.
        let pickerRow = showing.cell(for: cornerPicker)?.row
        pickerRow?.rowAlignment = .none
        pickerRow?.yPlacement = .top

        // One pane at a time: all of it at once is taller than a laptop screen.
        panes = [general, words, showing, learningView]
        paneSwitch.target = self
        paneSwitch.action = #selector(paneChanged)
        paneSwitch.selectedSegment = 0
        let stack = NSStackView(views: [paneSwitch] + panes)
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 18
        stack.translatesAutoresizingMaskIntoConstraints = false
        for pane in panes {
            pane.isHidden = pane !== general
            pane.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        let content = NSView()
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            content.widthAnchor.constraint(equalToConstant: 520),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 16),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -20),
        ])
        window.contentView = content
    }

    func select(pane: Int) {
        paneSwitch.selectedSegment = pane
        paneChanged()
    }

    @objc private func paneChanged() {
        recorder.stop()
        hideViewedKey()
        for (index, pane) in panes.enumerated() { pane.isHidden = index != paneSwitch.selectedSegment }
        refreshLearning()
        fitWindow()
    }

    func refreshLearning() { if !learningView.isHidden { learningView.refresh() } }

    /// Requests, answers and tokens for the chosen provider: since the app opened, and since it was first used.
    private func makeUsageTable() -> NSGridView {
        func cell(_ text: String, header: Bool = false) -> NSTextField {
            let field = NSTextField(labelWithString: text)
            field.font = header ? .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .medium)
                                : .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
            field.textColor = header ? .secondaryLabelColor : .labelColor
            return field
        }
        var rows: [[NSView]] = [[NSGridCell.emptyContentView, cell("This session", header: true), cell("All time", header: true)]]
        for title in ["Requests sent", "Answered", "Tokens sent", "Tokens received"] {
            let numbers = [cell("0"), cell("0")]
            usageCells.append(numbers)
            rows.append([cell(title, header: true)] + numbers)
        }
        lastAnswer.font = .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        rows.append([cell("Last answer", header: true), lastAnswer])
        let table = NSGridView(views: rows)
        table.rowSpacing = 3
        table.columnSpacing = 18
        table.column(at: 1).xPlacement = .trailing
        table.column(at: 2).xPlacement = .trailing
        tokenRows = [table.row(at: 3), table.row(at: 4)]
        // The last row's value is words, not a number: let it run across both columns from the left.
        table.mergeCells(inHorizontalRange: NSRange(location: 1, length: 2), verticalRange: NSRange(location: 5, length: 1))
        table.cell(atColumnIndex: 1, rowIndex: 5).xPlacement = .leading
        return table
    }

    /// A two-column form: labels on the right edge of a fixed first column, so every pane lines up.
    private static func grid(_ rows: [[NSView]]) -> NSGridView {
        let grid = NSGridView(views: rows)
        grid.rowSpacing = 9
        grid.columnSpacing = 10
        grid.rowAlignment = .firstBaseline
        grid.column(at: 0).xPlacement = .trailing
        grid.column(at: 0).width = 104
        for index in 0..<grid.numberOfRows where grid.cell(atColumnIndex: 0, rowIndex: index).contentView is NSBox {
            grid.mergeCells(inHorizontalRange: NSRange(location: 0, length: 2), verticalRange: NSRange(location: index, length: 1))
            grid.row(at: index).rowAlignment = .none
            grid.row(at: index).topPadding = 6
            grid.row(at: index).bottomPadding = 6
            grid.cell(atColumnIndex: 0, rowIndex: index).xPlacement = .fill
        }
        return grid
    }

    // MARK: Building blocks

    private static func label(_ text: String) -> NSTextField { NSTextField(labelWithString: text) }

    private static func note(_ text: String) -> NSTextField {
        let note = NSTextField(wrappingLabelWithString: text)
        note.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        note.textColor = .secondaryLabelColor
        note.preferredMaxLayoutWidth = 350
        return note
    }

    static func milliseconds(_ time: TimeInterval) -> String { "\(Int((time * 1000).rounded())) ms" }

    /// Says plainly where the typed text goes, before anyone turns a provider on.
    private static func note(for provider: PredictionProvider, settings: Settings, reads: Bool) -> String {
        let current = settings.predictCurrentWord, next = settings.predictNextWord
        let words = current && next ? "the word you are typing and the next one" : current ? "the word you are typing" : next ? "the next word" : "nothing: both kinds of prediction are off"
        // What leaves the Mac depends on the reading option, so say which it is.
        let text = reads ? "the text before the cursor (up to \(WordTracker.contextLimit) characters, read from the app in front)"
                         : "the last few sentences you type"
        let privacy = reads ? "Password fields are never read." : "Nothing typed into a password field is used, and the text is forgotten when you click elsewhere or switch apps."
        switch provider {
        case .off: return "Local word and sequence statistics, a bundled vocabulary and macOS spelling provide suggestions immediately. No model is used and nothing leaves this Mac. Inspect or clear personal learning in Advanced."
        case .apple: return "Predicts \(words) with the model built into macOS, from \(text). Nothing leaves this Mac. \(privacy)"
        default:
            let company = provider.company ?? ""
            var job = "which predicts \(words)."
            if provider.ranksOnly {
                // These two choose among options and write nothing, so say where the options come from.
                var parts: [String] = []
                if current {
                    parts.append("Word completions combine your learned vocabulary, the dictionary and enabled spelling suggestions.")
                }
                if next { parts.append("Next words use learned two-/three-word sequences and bundled examples.") }
                job = "which can choose among words but not think of any. " + (parts.isEmpty ? "Both kinds of prediction are off." : parts.joined(separator: " "))
            }
            return "Sends \(text)\(provider.ranksOnly ? " and up to 64 candidate words, including learned words," : "") to \(company), \(job) Local suggestions appear first. Each request is billed to your key. \(privacy)"
        }
    }

    private static func row(_ views: NSView...) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.spacing = 8
        stack.alignment = .firstBaseline
        return stack
    }

    private static func separator() -> NSBox {
        let box = NSBox()
        box.boxType = .separator
        return box
    }

    // MARK: Showing

    func show() {
        onFocusChange?(true)
        if !window.isVisible { window.center() }
        // The app has no Dock icon, so nothing else brings its window forward.
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    /// Fills every control from the settings. Runs whenever anything changes.
    func refresh(trusted: Bool, hotkeyRefused: Bool, predictionStatus: String?, usage: Usage) {
        let provider = settings.aiProvider
        if displayedProvider != provider {
            hideViewedKey()
            displayedProvider = provider
        }
        let active = settings.showSuggestions && provider != .off
        providerPopup.selectItem(at: PredictionProvider.allCases.firstIndex(of: provider) ?? 0)
        providerPopup.isEnabled = settings.showSuggestions
        nextWord.state = settings.predictNextWord ? .on : .off
        spellingToo.state = settings.spellingWithAI ? .on : .off
        currentWord.state = settings.predictCurrentWord ? .on : .off
        readText.state = settings.readFocusedText ? .on : .off
        ownLine.state = settings.splitAISuggestions ? .on : .off
        for option in [nextWord, currentWord, readText] { option.isEnabled = settings.showSuggestions }
        spellingToo.isEnabled = active
        ownLine.isEnabled = active
        // Reading another app's text is an Accessibility feature; without access the box cannot do anything.
        if !trusted { readText.isEnabled = false }
        keyRow?.isHidden = !provider.needsKey
        // Listing settings must never retrieve secret data or trigger a Keychain prompt.
        let saved = provider.needsKey ? savedKeys[provider] ?? nil : nil
        let mask = saved.map(KeyStore.mask)
        let hasKey = provider.needsKey && (saved != nil || keys.has(provider))
        viewKeyButton.isHidden = !provider.needsKey
        viewKeyButton.isEnabled = hasKey
        if !hasKey { hideViewedKey() }
        keyField.placeholderString = hasKey ? "Paste a key to replace it" : "Paste your \(provider.company ?? "") key"
        saveKeyButton.isEnabled = !keyField.stringValue.isEmpty
        removeKeyButton.isHidden = !provider.needsKey

        // The line under the field: which key is saved, and whether it has been proven to work.
        keyStateRow?.isHidden = provider == .off || (provider.needsKey && !hasKey)
        let name = provider.needsKey ? (mask ?? "Saved key") : "On this Mac"
        let check = checks[provider]
        keyIcon.isHidden = provider.needsKey && check == nil
        let symbol: String, tint: NSColor
        switch check {
        case .testing: (symbol, tint, keyLabel.stringValue) = ("clock", .secondaryLabelColor, "\(name)  testing…")
        case .works: (symbol, tint, keyLabel.stringValue) = ("checkmark.circle.fill", .systemGreen, "\(name)  works")
        case .failed: (symbol, tint, keyLabel.stringValue) = ("xmark.circle.fill", .systemRed, "\(name)  failed")
        case nil: (symbol, tint, keyLabel.stringValue) = ("key.fill", .secondaryLabelColor, provider.needsKey ? "Saved key — click Test" : "\(name)  untested")
        }
        keyIcon.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        keyIcon.contentTintColor = tint
        testButton.isEnabled = check != .testing

        providerNote.stringValue = Self.note(for: provider, settings: settings, reads: settings.readFocusedText && trusted)
        var problem = !settings.showSuggestions ? nil : provider.needsKey && !hasKey ? "Add an API key to use \(provider.title)." : predictionStatus
        if case .failed(let reason) = check { problem = reason }
        providerStatus.stringValue = problem ?? ""
        providerStatusRow?.isHidden = provider == .off || problem == nil

        // The usage table, to hold against the provider's own dashboard. Hidden until there is something to count.
        usageRow?.isHidden = provider == .off || usage.total.sent == 0
        let counts: [(PredictionUsage) -> Int] = [{ $0.sent }, { $0.answered }, { $0.tokensIn }, { $0.tokensOut }]
        for (cells, count) in zip(usageCells, counts) {
            cells[0].stringValue = count(usage.session).formatted()
            cells[1].stringValue = count(usage.total).formatted()
        }
        // Apple Intelligence runs on this Mac and reports no tokens; neither does a provider that leaves them out.
        for row in tokenRows { row.isHidden = usage.total.tokensIn + usage.total.tokensOut == 0 }
        let words = usage.lastCount.map { $0 == 0 ? "no words" : $0 == 1 ? "1 word" : "\($0) words" }
        lastAnswer.stringValue = [usage.lastLatency.map(Self.milliseconds), words].compactMap { $0 }.joined(separator: ", ")
        if lastAnswer.stringValue.isEmpty { lastAnswer.stringValue = "none yet" }
        layoutPopup.removeAllItems()
        for group in LayoutCatalog.groups(store.layouts) {
            layoutPopup.menu?.addItem(.sectionHeader(title: group.name))
            for layout in group.layouts {
                // Add directly so duplicate display names still have distinct ids.
                let item = NSMenuItem(title: layout.name, action: nil, keyEquivalent: "")
                item.representedObject = layout.id
                item.indentationLevel = 1
                layoutPopup.menu?.addItem(item)
            }
        }
        let current = store.layout(id: settings.layoutID)?.id
        layoutPopup.select(layoutPopup.itemArray.first { ($0.representedObject as? String) == current })
        problemsLabel.stringValue = store.problems.joined(separator: "\n")
        problemsRow?.isHidden = store.problems.isEmpty
        appearancePopup.selectItem(at: PanelAppearance.allCases.firstIndex(of: settings.appearance) ?? 0)
        opacitySlider.doubleValue = settings.opacity
        opacityLabel.stringValue = "\(Int((settings.opacity * 100).rounded()))%"
        showAtLaunch.state = settings.showAtLaunch ? .on : .off
        openAtLogin.state = SMAppService.mainApp.status == .enabled ? .on : .off
        highlight.state = settings.highlightPhysicalKeys ? .on : .off
        keySounds.state = settings.keySounds ? .on : .off
        iconTooltips.state = settings.showIconTooltips ? .on : .off
        tooltipDelayPopup.selectItem(at: Settings.tooltipDelays.firstIndex(of: settings.tooltipDelay) ?? 2)
        tooltipDelayPopup.isEnabled = settings.showIconTooltips
        aboveLaunchers.state = settings.aboveLaunchers ? .on : .off
        suggestions.state = settings.showSuggestions ? .on : .off
        smartPunctuation.state = settings.smartPunctuation ? .on : .off
        exportButton.isEnabled = store.layout(id: settings.layoutID)?.source != nil
        if !recorder.isRecording { recorder.hotkey = settings.hotkey }
        clearButton.isEnabled = settings.hotkey != nil
        shortcutNote.stringValue = hotkeyRefused
            ? "macOS refused this shortcut. Another app probably uses it; choose a different one."
            : "Shows or hides the keyboard from any app. Press Esc to cancel recording."
        shortcutNote.textColor = hotkeyRefused ? .systemRed : .secondaryLabelColor
        cornerPicker.corners = settings.hotCorners
        delayPopup.selectItem(at: Settings.cornerDelays.firstIndex(of: settings.hotCornerDelay) ?? 1)
        permissionLabel.stringValue = trusted ? "Accessibility access is on." : "Needs Accessibility access to type."
        permissionLabel.textColor = trusted ? .secondaryLabelColor : .systemOrange
        permissionRow?.isHidden = trusted
        refreshLearning()
        fitWindow()
    }

    /// Rows come and go, so the window follows its content, growing downward.
    private func fitWindow() {
        guard let size = window.contentView?.fittingSize, size != window.contentView?.frame.size else { return }
        var frame = window.frameRect(forContentRect: NSRect(origin: .zero, size: size))
        frame.origin = NSPoint(x: window.frame.minX, y: window.frame.maxY - frame.height)
        window.setFrame(frame, display: true)
    }

    /// Enables Save as soon as there is something to save.
    func controlTextDidChange(_ notification: Notification) {
        saveKeyButton.isEnabled = !keyField.stringValue.isEmpty
    }

    func windowWillClose(_ notification: Notification) { recorder.stop(); hideViewedKey(); onFocusChange?(false) }
    func windowDidResignKey(_ notification: Notification) { recorder.stop(); hideViewedKey(); onFocusChange?(window.attachedSheet != nil) }
    func windowDidBecomeKey(_ notification: Notification) { onFocusChange?(true) }

    // MARK: Actions

    @objc private func layoutChanged() {
        if let id = layoutPopup.selectedItem?.representedObject as? String { settings.layoutID = id }
    }

    @objc private func reloadLayouts() { onReloadLayouts?() }

    @objc private func openLayoutsFolder() {
        guard let folder = store.userFolder else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(folder)
    }

    @objc private func appearanceChanged() {
        settings.appearance = PanelAppearance.allCases[max(appearancePopup.indexOfSelectedItem, 0)]
    }

    @objc private func opacityChanged() { settings.opacity = (opacitySlider.doubleValue * 20).rounded() / 20 }
    @objc private func showAtLaunchChanged() { settings.showAtLaunch = showAtLaunch.state == .on }
    @objc private func highlightChanged() { settings.highlightPhysicalKeys = highlight.state == .on }
    @objc private func keySoundsChanged() { settings.keySounds = keySounds.state == .on }
    @objc private func iconTooltipsChanged() { settings.showIconTooltips = iconTooltips.state == .on }
    @objc private func smartPunctuationChanged() { settings.smartPunctuation = smartPunctuation.state == .on }
    @objc private func aboveLaunchersChanged() { settings.aboveLaunchers = aboveLaunchers.state == .on }
    @objc private func suggestionsChanged() { settings.showSuggestions = suggestions.state == .on }

    @objc private func providerChanged() {
        hideViewedKey()
        keyField.stringValue = ""
        settings.aiProvider = PredictionProvider.allCases[max(providerPopup.indexOfSelectedItem, 0)]
    }

    @objc private func nextWordChanged() { settings.predictNextWord = nextWord.state == .on }
    @objc private func currentWordChanged() { settings.predictCurrentWord = currentWord.state == .on }
    @objc private func readTextChanged() { settings.readFocusedText = readText.state == .on }
    @objc private func spellingTooChanged() { settings.spellingWithAI = spellingToo.state == .on }
    @objc private func ownLineChanged() { settings.splitAISuggestions = ownLine.state == .on }

    @objc private func saveKey() {
        let provider = settings.aiProvider
        let key = keyField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard provider.needsKey, !key.isEmpty else { return }
        guard keys.write(provider, key) else { return keychainFailed() }
        keyField.stringValue = ""
        keyChanged(provider)
        savedKeys[provider] = .some(key)
        onKeyLoaded?(provider, key)
        onRefresh?()
    }

    @objc private func removeKey() {
        let provider = settings.aiProvider
        guard keys.write(provider, nil) else { return keychainFailed() }
        keyChanged(provider)
    }

    /// Whatever was known about the old key no longer holds.
    private func keyChanged(_ provider: PredictionProvider) {
        hideViewedKey()
        savedKeys[provider] = nil
        checks[provider] = nil
        settings.verifiedProviders.remove(provider)
        onKeyChange?(provider)
    }

    @objc func toggleKeyVisibility() {
        if !revealedKeyField.stringValue.isEmpty { hideViewedKey(); return }
        guard settings.aiProvider.needsKey, let key = loadKey(settings.aiProvider) else { return }
        revealedKeyField.stringValue = key
        revealedKeyRow?.isHidden = false
        viewKeyButton.title = "Hide Key"
        fitWindow()
    }

    private func hideViewedKey() {
        revealedKeyField.stringValue = ""
        revealedKeyRow?.isHidden = true
        viewKeyButton.title = "View Key"
        fitWindow()
    }

    private func loadKey(_ provider: PredictionProvider) -> String? {
        if let key = savedKeys[provider] ?? nil { return key }
        guard let key = keys.read(provider), !key.isEmpty else { return nil }
        savedKeys[provider] = .some(key)
        onKeyLoaded?(provider, key)
        return key
    }

    @objc func testProvider() {
        let provider = settings.aiProvider
        guard provider != .off, checks[provider] != .testing, let onTest else { return }
        if provider.needsKey, loadKey(provider) == nil {
            checks[provider] = .failed("Could not read the saved key. Click Test to try again, or save a replacement.")
            onRefresh?()
            return
        }
        checks[provider] = .testing
        onRefresh?()
        onTest { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let took):
                self.checks[provider] = .works(took)
                self.settings.verifiedProviders.insert(provider)
            case .failure(let problem):
                self.checks[provider] = .failed(problem.message)
                self.settings.verifiedProviders.remove(provider)
            }
            self.onRefresh?()
        }
    }

    private func keychainFailed() {
        let alert = NSAlert()
        alert.messageText = "Could not change the Keychain"
        alert.informativeText = "macOS refused to save or remove the key. Unlock the login Keychain and try again."
        alert.beginSheetModal(for: window)
    }

    /// Saves a copy of the current layout's file, by default into the user's layouts folder.
    @objc private func exportLayout() {
        guard let layout = store.layout(id: settings.layoutID) else { return }
        let panel = NSSavePanel()
        panel.title = "Export Layout"
        panel.message = "Save a copy of “\(layout.name)” to edit. Kept in this folder, it joins the Layout list."
        panel.allowedContentTypes = [.json]
        // The layout's name stays in the file's, without characters a file name can't hold.
        panel.nameFieldStringValue = "ArfanKeys1-layout-\(layout.name.replacingOccurrences(of: "[/:]", with: "-", options: .regularExpression))-\(exportDay()).json"
        if let folder = store.userFolder {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            panel.directoryURL = folder
        }
        panel.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .OK, let url = panel.url else { return }
            do {
                try self.store.export(layout, to: url)
                self.onReloadLayouts?()
                NSWorkspace.shared.activateFileViewerSelecting([url])
            } catch {
                let alert = NSAlert()
                alert.messageText = "Could not export the layout"
                alert.informativeText = (error as? LayoutError)?.description ?? error.localizedDescription
                alert.beginSheetModal(for: self.window)
            }
        }
    }
    @objc private func clearShortcut() { settings.hotkey = nil }
    @objc private func requestPermission() { onPermissionRequest?() }

    @objc private func tooltipDelayChanged() {
        settings.tooltipDelay = Settings.tooltipDelays[max(tooltipDelayPopup.indexOfSelectedItem, 0)]
    }

    @objc private func delayChanged() {
        settings.hotCornerDelay = Settings.cornerDelays[max(delayPopup.indexOfSelectedItem, 0)]
    }

    @objc private func openAtLoginChanged() {
        do {
            if openAtLogin.state == .on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            let alert = NSAlert()
            alert.messageText = "Could not change the login item"
            alert.informativeText = "\(error.localizedDescription)\n\nThis works best once ArfanKeys1 is in the Applications folder."
            alert.beginSheetModal(for: window)
        }
        openAtLogin.state = SMAppService.mainApp.status == .enabled ? .on : .off
    }
}
