import AppKit

/// A panel that floats over everything and never takes keyboard focus, so
/// what you tap goes to the app you were typing in.
final class KeyboardPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// A header control that works on the first click in a panel that is never key.
final class HeaderButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    func configure(symbol: String, description: String, target: AnyObject, action: Selector) {
        image = NSImage(systemSymbolName: symbol, accessibilityDescription: description)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 11, weight: .semibold))
        isBordered = false
        imagePosition = .imageOnly
        contentTintColor = .secondaryLabelColor
        toolTip = description
        self.target = target
        self.action = action
        translatesAutoresizingMaskIntoConstraints = false
    }
}

/// The strip above the keys: drag it to move the keyboard.
final class HeaderView: NSView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
}

final class KeyboardPanelController: NSObject {
    static let headerHeight: CGFloat = 28
    /// The key size a new keyboard opens at, in points.
    static let defaultUnit: CGFloat = 54
    private static let frameName = "ArfanKeys1Panel"

    let panel: KeyboardPanel
    let keyboardView: KeyboardView
    let closeButton: HeaderButton
    let menuButton: HeaderButton
    var menuProvider: (() -> NSMenu)? { didSet { keyboardView.menuProvider = menuProvider } }
    var onPermissionRequest: (() -> Void)?
    /// Called for each click that should make a sound.
    var onKeySound: ((KeySoundKind) -> Void)?
    /// Called when the provider's state changes, so Settings can show it.
    var onPredictionStatus: (() -> Void)?
    /// Called when the provider badge is clicked.
    var onBadgeClick: (() -> Void)?
    /// With a provider on: whether the spelling service's words are shown as well as its own.
    var showsSpelling = true { didSet { if showsSpelling != oldValue { refreshSuggestions() } } }
    /// Whether to read the text before the cursor from the app in front. Needs Accessibility access.
    var smartPunctuation: Bool {
        get { engine.smartPunctuation }
        set { engine.smartPunctuation = newValue }
    }

    var readsFocusedText = false {
        didSet {
            if !readsFocusedText { readGeneration += 1 }
            guard readsFocusedText, !oldValue else { return }
            wake(NSWorkspace.shared.frontmostApplication)
            readContext(after: 0.3)
        }
    }
    /// Reads that text. Slow when the other app is, so it is never called on the main thread.
    var focusedText: () -> String? = FocusedText.beforeCursor
    /// Asks an app to make its text readable. The self-tests replace it, so they never touch another app.
    var wake: (NSRunningApplication?) -> Void = FocusedText.wake
    var words = WordList.shared
    var allowsLearning: () -> Bool = FocusedText.allowsLearning
    let vocabulary: LearnedVocabulary
    private let candidateBuilder = LocalCandidateBuilder()
    private(set) var candidateSnapshot: [String] = []
    var aboveLaunchers = true { didSet { updateWindowLevel() } }
    var settingsActive = false { didSet { updateWindowLevel() } }
    var menuTracking = false { didSet { updateWindowLevel() } }
    private let readQueue = DispatchQueue(label: "io.github.imarfanc.arfankeys1.focused-text")
    /// Counts typing and clicking, so a read that finishes after the text moved on is dropped.
    private var readGeneration = 0
    /// Whether to light up keys pressed on the physical keyboard. Needs Accessibility access.
    var followsPhysicalKeyboard = false { didSet { updateMonitor() } }
    let suggestionBar = SuggestionBar()
    let tracker = WordTracker()
    let predictor = Predictor()
    /// What the suggestion strip is showing answers for. A late answer to an older question is dropped.
    private var query: PredictionQuery?
    private(set) var showsSuggestions = false
    /// The Settings choice. A layout can still leave the strip out.
    private var wantsSuggestions = false
    /// Gives the provider's words a row of their own above the local ones. The owner sets it only while a provider can answer.
    var splitsSmartSuggestions = false {
        didSet {
            guard splitsSmartSuggestions != oldValue else { return }
            applySuggestionStrip(adjustingFrame: true)
            showSuggestions()
        }
    }

    private let engine: KeyboardEngine
    private var barHeight: NSLayoutConstraint!
    private var capsTimer: Timer?
    private var capsWasOn = false
    private let titleLabel = NSTextField(labelWithString: "")
    private let permissionButton = HeaderButton(frame: .zero)
    private var layout: KeyboardLayout?
    private var restoredFrame = false
    private var monitor: Any?
    private var pruneTimer: Timer?

    /// `remembersFrame` is off in the self-tests, which must not touch real settings.
    init(engine: KeyboardEngine, remembersFrame: Bool = true, vocabulary: LearnedVocabulary = LearnedVocabulary(url: nil)) {
        self.engine = engine
        self.vocabulary = vocabulary
        keyboardView = KeyboardView(engine: engine)
        panel = KeyboardPanel(contentRect: NSRect(x: 0, y: 0, width: 800, height: 340),
                              styleMask: [.titled, .fullSizeContentView, .resizable, .nonactivatingPanel],
                              backing: .buffered, defer: true)
        closeButton = HeaderButton(frame: .zero)
        menuButton = HeaderButton(frame: .zero)
        super.init()
        closeButton.configure(symbol: "xmark", description: "Hide keyboard", target: self, action: #selector(hide))
        menuButton.configure(symbol: "ellipsis.circle", description: "Layouts and settings", target: self, action: #selector(showMenu))

        panel.titlebarAppearsTransparent = true
        panel.titleVisibility = .hidden
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            panel.standardWindowButton(button)?.isHidden = true
        }
        panel.isFloatingPanel = true
        updateWindowLevel()
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.animationBehavior = .utilityWindow

        let material = NSVisualEffectView()
        material.material = .hudWindow
        material.blendingMode = .behindWindow
        material.state = .active
        panel.contentView = material

        let header = HeaderView()
        titleLabel.font = .systemFont(ofSize: 12, weight: .semibold)
        titleLabel.textColor = .secondaryLabelColor
        titleLabel.lineBreakMode = .byTruncatingTail
        permissionButton.isBordered = false
        permissionButton.target = self
        permissionButton.action = #selector(requestPermission)
        permissionButton.attributedTitle = NSAttributedString(
            string: "⚠ Allow Accessibility access to type",
            attributes: [.font: NSFont.systemFont(ofSize: 12, weight: .semibold), .foregroundColor: NSColor.systemYellow])
        permissionButton.isHidden = true
        for view in [header, suggestionBar, keyboardView, titleLabel, permissionButton] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
        }
        material.addSubview(header)
        material.addSubview(suggestionBar)
        material.addSubview(keyboardView)
        suggestionBar.isHidden = true
        barHeight = suggestionBar.heightAnchor.constraint(equalToConstant: 0)
        for view in [closeButton, menuButton, titleLabel, permissionButton] as [NSView] { header.addSubview(view) }
        // The title gives way before anything else when the keyboard is narrow.
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        permissionButton.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let centredTitle = titleLabel.centerXAnchor.constraint(equalTo: header.centerXAnchor)
        let centredPermission = permissionButton.centerXAnchor.constraint(equalTo: header.centerXAnchor)
        centredTitle.priority = .defaultLow
        centredPermission.priority = .defaultLow
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: material.topAnchor),
            header.leadingAnchor.constraint(equalTo: material.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: material.trailingAnchor),
            header.heightAnchor.constraint(equalToConstant: Self.headerHeight),
            suggestionBar.topAnchor.constraint(equalTo: header.bottomAnchor),
            suggestionBar.leadingAnchor.constraint(equalTo: material.leadingAnchor),
            suggestionBar.trailingAnchor.constraint(equalTo: material.trailingAnchor),
            barHeight,
            keyboardView.topAnchor.constraint(equalTo: suggestionBar.bottomAnchor),
            keyboardView.leadingAnchor.constraint(equalTo: material.leadingAnchor),
            keyboardView.trailingAnchor.constraint(equalTo: material.trailingAnchor),
            keyboardView.bottomAnchor.constraint(equalTo: material.bottomAnchor),
            closeButton.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 9),
            closeButton.centerYAnchor.constraint(equalTo: header.centerYAnchor, constant: 1),
            closeButton.widthAnchor.constraint(equalToConstant: 22),
            closeButton.heightAnchor.constraint(equalToConstant: 22),
            menuButton.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -9),
            menuButton.centerYAnchor.constraint(equalTo: closeButton.centerYAnchor),
            menuButton.widthAnchor.constraint(equalToConstant: 22),
            menuButton.heightAnchor.constraint(equalToConstant: 22),
            centredTitle, centredPermission,
            titleLabel.centerYAnchor.constraint(equalTo: closeButton.centerYAnchor),
            titleLabel.leadingAnchor.constraint(greaterThanOrEqualTo: closeButton.trailingAnchor, constant: 4),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: menuButton.leadingAnchor, constant: -4),
            permissionButton.centerYAnchor.constraint(equalTo: closeButton.centerYAnchor),
            permissionButton.leadingAnchor.constraint(greaterThanOrEqualTo: closeButton.trailingAnchor, constant: 4),
            permissionButton.trailingAnchor.constraint(lessThanOrEqualTo: menuButton.leadingAnchor, constant: -4),
        ])

        if remembersFrame {
            restoredFrame = panel.setFrameUsingName(Self.frameName)
            panel.setFrameAutosaveName(Self.frameName)
        }
        engine.onChange = { [weak self] in self?.keyboardView.needsDisplay = true }
        // Smart punctuation checks the space is there, but only reads the field when reading is on.
        engine.textBeforeCursor = { [weak self] in self?.readsFocusedText == true ? FocusedText.beforeCursor() : nil }
        keyboardView.onMenuTracking = { [weak self] in self?.menuTracking = $0 }
        engine.onInput = { [weak self] input in
            guard let self, self.showsSuggestions else { return }
            self.tracker.handle(input)
            self.readContext()
        }
        tracker.onChange = { [weak self] in self?.refreshSuggestions() }
        tracker.learning.allow = { [weak self] in self?.allowsLearning() ?? false }
        tracker.learning.commit = { [weak vocabulary] in vocabulary?.record($0, after: $1) }
        predictor.onSuggestions = { [weak self] query, _ in
            guard let self, query == self.query else { return }
            self.showSuggestions()
        }
        predictor.onStatus = { [weak self] in
            self?.updateBadge()
            self?.onPredictionStatus?()
        }
        suggestionBar.onBadgeClick = { [weak self] in self?.onBadgeClick?() }
        suggestionBar.onPick = { [weak self] suggestion in
            guard let self else { return }
            let change = self.tracker.replacement(for: suggestion)
            self.onKeySound?(.key)
            self.engine.insert(change.text, deleting: change.deleting)
            // The picked word becomes context for local and provider next-word predictions.
            if self.tracker.keepsContext { self.tracker.accept(suggestion) } else { self.tracker.reset() }
            self.readContext(after: 0.12)
        }
        // Another app coming forward means a different text field; what was typed no longer applies.
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(frontAppChanged),
                                                          name: NSWorkspace.didActivateApplicationNotification, object: nil)
        keyboardView.onPress = { [weak self] key in self?.onKeySound?(KeySoundKind.kind(for: key)) }
    }

    deinit {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        if let monitor { NSEvent.removeMonitor(monitor) }
        pruneTimer?.invalidate()
        capsTimer?.invalidate()
    }

    // MARK: Showing

    var isVisible: Bool { panel.isVisible }

    func show() {
        guard !panel.isVisible else { return }
        // Without activating: the app in front keeps the keyboard focus.
        panel.orderFrontRegardless()
        updateMonitor()
        readContext()
        // Caps Lock can change on the physical keyboard, which sends no event this app is sure to see.
        capsWasOn = engine.latch(.capsLock) != .off
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            guard let self else { return }
            let on = self.engine.latch(.capsLock) != .off
            if on != self.capsWasOn {
                self.capsWasOn = on
                self.keyboardView.needsDisplay = true
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        capsTimer = timer
    }

    @objc func hide() {
        guard panel.isVisible else { return }
        readGeneration += 1
        keyboardView.endPress()
        engine.reset()
        tracker.reset()
        predictor.update(nil)
        vocabulary.flush()
        panel.orderOut(nil)
        updateMonitor()
        capsTimer?.invalidate()
        capsTimer = nil
    }

    func toggle() { isVisible ? hide() : show() }

    func releaseModifiers() { engine.reset() }

    /// The assistive-technology level is designed for controls such as on-screen keyboards.
    /// Yield while our menus or Settings are in use so they remain accessible.
    private func updateWindowLevel() {
        panel.level = aboveLaunchers && !settingsActive && !menuTracking
            ? NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.assistiveTechHighWindow))) : .floating
        if panel.isVisible, !settingsActive, !menuTracking { panel.orderFrontRegardless() }
    }

    @objc private func showMenu() {
        guard let menu = menuProvider?() else { return }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: menuButton.bounds.maxY + 4), in: menuButton)
    }

    @objc private func requestPermission() { onPermissionRequest?() }

    @objc private func frontAppChanged() {
        readGeneration += 1
        engine.noteExternalInput()
        tracker.reset()
        guard readsFocusedText else { return }
        wake(NSWorkspace.shared.frontmostApplication)
        readContext(after: 0.3)
    }

    /// Reads the text before the cursor shortly from now, once the app in front has taken the keystroke in.
    private func readContext(after delay: TimeInterval = 0.06) {
        guard readsFocusedText, showsSuggestions, tracker.keepsContext else { return }
        readGeneration += 1
        let generation = readGeneration, read = focusedText
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.readGeneration == generation else { return }
            self.readQueue.async {
                let text = read()
                DispatchQueue.main.async {
                    guard self.readGeneration == generation, let text else { return }
                    self.tracker.adopt(text)
                }
            }
        }
    }

    // MARK: Suggestions

    /// The macOS spelling service's words. With a provider on they can be switched off, and then it is not asked at all.
    private var spelling: [String] {
        showsSpelling || predictor.provider == .off ? tracker.suggestions(limit: 12) : []
    }

    func refreshSuggestions() {
        let enabled = tracker.word.isEmpty ? predictor.predictsNextWord : predictor.predictsCurrentWord
        candidateSnapshot = enabled && showsSuggestions && !tracker.isSecure()
            ? candidateBuilder.candidates(context: tracker.context, word: tracker.word, personal: vocabulary, dictionary: words, spelling: spelling) : []
        let query = PredictionQuery(context: tracker.context, word: tracker.word,
                                    candidates: predictor.provider.ranksOnly ? candidateSnapshot : [], picksFew: predictor.provider.ranksOnly)
        self.query = query
        showSuggestions()
        predictor.update(showsSuggestions && !tracker.isSecure() ? query : nil)
    }

    /// Show the provider's best answers, then local candidates and spelling completions.
    private func showSuggestions() {
        let smart = query.flatMap(predictor.cached) ?? []
        let spelling = self.spelling
        // The word exactly as typed comes first, so finishing it is one click like any other suggestion.
        let literal = tracker.word.isEmpty ? [] : [tracker.word]
        var seen = Set(literal)
        // Alone, a ranking provider's answer is every candidate reordered; its best few are the point.
        let lead = Array(smart.prefix(PredictionService.limit)).filter { seen.insert($0).inserted }
        let local = candidateSnapshot.filter { seen.insert($0).inserted } + spelling.filter { seen.insert($0).inserted }
        // On one row the provider's words take room from the local ones; on two, each row has its own.
        suggestionBar.suggestions = literal + lead + Array(local.prefix(splitsSmartSuggestions ? 12 : max(12 - lead.count, 0)))
        suggestionBar.literalCount = literal.count
        // Mark the provider's leading choices separately from the local fallback.
        suggestionBar.smartCount = lead.count
    }

    /// The badge at the end of the strip: which provider, and whether it is answering.
    func updateBadge() {
        let provider = predictor.provider
        guard provider != .off else { return suggestionBar.badge = nil }
        let usage = predictor.session[provider] ?? PredictionUsage()
        var detail = "\(provider.title): \(usage.sent) requests sent, \(usage.answered) answered since the app opened."
        if let problem = predictor.status { detail = "\(provider.title): \(problem)" }
        suggestionBar.badge = SuggestionBar.Badge(name: provider.badge.name, symbol: provider.badge.symbol,
                                                  activity: predictor.status == nil ? predictor.activity : .failed, detail: detail)
    }

    // MARK: Appearance

    func setTrusted(_ trusted: Bool) {
        permissionButton.isHidden = trusted
        titleLabel.isHidden = !trusted
        updateMonitor()
    }

    func apply(opacity: Double, appearance: PanelAppearance) {
        panel.alphaValue = opacity
        panel.appearance = appearance.appearance
    }

    func redraw() { keyboardView.needsDisplay = true }

    /// Shows or hides the suggestion strip, unless the layout leaves it out.
    func setShowsSuggestions(_ wanted: Bool) {
        wantsSuggestions = wanted
        applySuggestionStrip(adjustingFrame: true)
    }

    /// The panel grows or shrinks by the strip's height, one or two rows, so the keys keep their size.
    private func applySuggestionStrip(adjustingFrame: Bool) {
        let shows = wantsSuggestions && layout?.showsSuggestions != false
        suggestionBar.splitsRows = splitsSmartSuggestions
        let height = shows ? SuggestionBar.height * CGFloat(suggestionBar.rowCount) : 0
        guard height != barHeight.constant else { return }
        let change = height - barHeight.constant
        barHeight.constant = height
        if shows != showsSuggestions {
            readGeneration += 1
            showsSuggestions = shows
            suggestionBar.isHidden = !shows
            tracker.reset()
            updateMonitor()
        }
        if let layout { panel.contentMinSize = contentSize(for: layout, unit: 20) }
        // Before the first layout there is no frame to adjust: the saved or default one already allows for the strip.
        guard adjustingFrame, layout != nil else { return }
        var frame = panel.frame
        frame.origin.y -= change
        frame.size.height += change
        place(frame)
    }

    /// Shows a layout. Switching layouts keeps the key size and the top left
    /// corner, so the keyboard changes shape in place.
    func setLayout(_ new: KeyboardLayout?) {
        let old = layout
        layout = new
        keyboardView.layout = new
        titleLabel.stringValue = new?.name ?? "Keyboard"
        guard let new else { return }
        applySuggestionStrip(adjustingFrame: old != nil)
        let insets = KeyboardView.padding.left + KeyboardView.padding.right
        panel.contentMinSize = contentSize(for: new, unit: 20)
        if let old, old.id != new.id || old.size != new.size {
            // A much wider layout shrinks its keys to fit the screen rather than squeezing them.
            let room = (panel.screen ?? NSScreen.main)?.visibleFrame.width ?? .greatestFiniteMagnitude
            let unit = min((panel.frame.width - insets) / old.size.width, (room - insets) / new.size.width)
            let size = contentSize(for: new, unit: unit)
            place(NSRect(x: panel.frame.minX, y: panel.frame.maxY - size.height, width: size.width, height: size.height))
        } else if old == nil, !restoredFrame {
            let size = contentSize(for: new, unit: Self.defaultUnit)
            let screen = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
            place(NSRect(x: screen.midX - size.width / 2, y: screen.minY + 24, width: size.width, height: size.height))
        }
    }

    /// A preset resets both dimensions, including a keyboard stretched by hand.
    func resize(to percent: Int) {
        guard Settings.sizePresets.contains(percent), let layout else { return }
        let room = (panel.screen ?? NSScreen.main)?.visibleFrame.size
            ?? CGSize(width: 1440, height: 900)
        let horizontalPadding = KeyboardView.padding.left + KeyboardView.padding.right
        let verticalPadding = Self.headerHeight + barHeight.constant + KeyboardView.padding.top + KeyboardView.padding.bottom
        let unit = min(Self.defaultUnit * CGFloat(percent) / 100,
                       (room.width - horizontalPadding) / layout.size.width,
                       (room.height - verticalPadding) / layout.size.height)
        let size = contentSize(for: layout, unit: unit)
        place(NSRect(x: panel.frame.minX, y: panel.frame.maxY - size.height, width: size.width, height: size.height))
    }

    var currentSizePreset: Int? {
        guard let layout else { return nil }
        return Settings.sizePresets.first {
            let size = contentSize(for: layout, unit: Self.defaultUnit * CGFloat($0) / 100)
            return abs(panel.frame.width - size.width) < 1 && abs(panel.frame.height - size.height) < 1
        }
    }

    private func contentSize(for layout: KeyboardLayout, unit: CGFloat) -> CGSize {
        let width = (unit * layout.size.width + KeyboardView.padding.left + KeyboardView.padding.right).rounded()
        return CGSize(width: width, height: Self.headerHeight + barHeight.constant + KeyboardView.height(for: layout, width: width))
    }

    /// Sets the frame, pulled back onto the screen it mostly sits on.
    private func place(_ frame: NSRect) {
        var frame = frame
        let screens = NSScreen.screens.map(\.visibleFrame)
        if let screen = screens.max(by: { $0.intersection(frame).width * $0.intersection(frame).height
                                          < $1.intersection(frame).width * $1.intersection(frame).height }) {
            frame.size.width = min(frame.width, screen.width)
            frame.size.height = min(frame.height, screen.height)
            frame.origin.x = min(max(frame.minX, screen.minX), screen.maxX - frame.width)
            frame.origin.y = min(max(frame.minY, screen.minY), screen.maxY - frame.height)
        }
        panel.setFrame(frame, display: true)
    }

    // MARK: Physical keyboard

    private func updateMonitor() {
        let wanted = (followsPhysicalKeyboard || showsSuggestions) && panel.isVisible && permissionButton.isHidden
        if !followsPhysicalKeyboard { keyboardView.physicalDown = [] }
        if wanted, monitor == nil {
            let events: NSEvent.EventTypeMask = [.keyDown, .keyUp, .flagsChanged, .leftMouseDown, .rightMouseDown]
            monitor = NSEvent.addGlobalMonitorForEvents(matching: events) { [weak self] event in self?.physical(event) }
        } else if !wanted, let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
            pruneTimer?.invalidate()
            pruneTimer = nil
            keyboardView.physicalDown = []
        }
    }

    private func physical(_ event: NSEvent) {
        // The keyboard's own taps already light the key that was clicked.
        if event.cgEvent?.getIntegerValueField(.eventSourceUserData) == SystemKeyOutput.marker { return }
        if [.keyDown, .leftMouseDown, .rightMouseDown].contains(event.type) { engine.noteExternalInput() }
        // A click elsewhere moves the cursor, so the word being followed is no longer the one being typed.
        // Where the cursor landed can be read back, if reading is on.
        if event.type == .leftMouseDown || event.type == .rightMouseDown {
            tracker.reset()
            return readContext(after: 0.15)
        }
        let code = CGKeyCode(event.keyCode)
        if event.type == .keyDown, showsSuggestions {
            // Navigation and forward-delete invalidate the pending word and sequence boundary.
            let movesCursor = [53, 115, 116, 117, 119, 121, 123, 124, 125, 126].contains(Int(code))
            if movesCursor || !event.modifierFlags.intersection([.command, .control]).isEmpty { tracker.reset() } else if code == 51 {
                tracker.handle(.deleteBackward)
            } else { tracker.typed(event.characters ?? "") }
            // After a paste, an undo or an arrow key only the app in front knows what the text is now.
            readContext()
        }
        guard followsPhysicalKeyboard else { return }
        switch event.type {
        case .keyDown: keyboardView.physicalDown.insert(code)
        case .keyUp: keyboardView.physicalDown.remove(code)
        default:
            // A modifier went down or up; its flag says which. Labels follow Shift and Option.
            if let modifier = KeyCatalog.key(for: code)?.modifier, modifier != .capsLock,
               CGEventFlags(rawValue: UInt64(event.modifierFlags.rawValue)).contains(modifier.flag) {
                keyboardView.physicalDown.insert(code)
            } else { keyboardView.physicalDown.remove(code) }
            keyboardView.needsDisplay = true
        }
        if pruneTimer == nil, !keyboardView.physicalDown.isEmpty {
            // A key-up can go missing, in a password field for one. Ask macOS what is really down.
            let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in self?.prune() }
            RunLoop.main.add(timer, forMode: .common)
            pruneTimer = timer
        }
    }

    private func prune() {
        keyboardView.physicalDown = keyboardView.physicalDown.filter { CGEventSource.keyState(.combinedSessionState, key: $0) }
        if keyboardView.physicalDown.isEmpty {
            pruneTimer?.invalidate()
            pruneTimer = nil
        }
    }
}
