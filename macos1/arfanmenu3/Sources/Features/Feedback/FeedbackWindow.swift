import AppKit

/// The Feedback window, opened from the Menu Panel's Feedback… item: a message
/// box, an optional name, a note that feedback is public, and Send.
///
/// Native AppKit rather than a page: it is one small form with no State
/// Snapshot to render, and its only network call stays in `Feedback`. Closing
/// it only orders it out, so a half-written message is still there next time.
/// A retry of the same text reuses the same id, so the server can drop a
/// second copy of a message whose first try got through without an answer.
@MainActor
final class FeedbackWindow: NSObject, NSWindowDelegate, NSTextViewDelegate {
    static let shared = FeedbackWindow()

    private let configuration: FeedbackConfiguration
    private var window: NSWindow?
    private var messageView: NSTextView!
    private var nameField: NSTextField!
    private var counter: NSTextField!
    private var status: NSTextField!
    private var spinner: NSProgressIndicator!
    private var sendButton: NSButton!
    private var viewButton: NSButton!

    private var attempt = Feedback.Attempt()
    private var sending = false

    init(configuration: FeedbackConfiguration = .bundled) {
        self.configuration = configuration
        super.init()
    }

    func show() {
        let window = self.window ?? build()
        self.window = window
        NSApp.activate(ignoringOtherApps: true)
        if !window.isVisible { window.center() }
        window.makeKeyAndOrderFront(nil)
        if !sending { window.makeFirstResponder(messageView) }
    }

    // MARK: Building

    private func build() -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 420),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.title = "Feedback"
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 400, height: 360)
        window.setFrameAutosaveName("Menu3.Feedback")
        window.delegate = self

        let heading = NSTextField(labelWithString: "Send feedback about ArfanMenu3")
        heading.font = .boldSystemFont(ofSize: NSFont.systemFontSize + 2)

        let notice = NSTextField(wrappingLabelWithString:
            "Feedback is public: anyone can read your message, and your name if you add one, on the feedback page. Don't include passwords or anything private.")
        notice.textColor = .secondaryLabelColor
        notice.preferredMaxLayoutWidth = 440

        let messageLabel = NSTextField(labelWithString: "Message")
        messageLabel.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .medium)

        let scroll = NSTextView.scrollableTextView()
        scroll.borderType = .bezelBorder
        scroll.hasVerticalScroller = true
        let text = scroll.documentView as! NSTextView
        text.font = .systemFont(ofSize: NSFont.systemFontSize)
        text.isRichText = false
        text.allowsUndo = true
        text.isAutomaticQuoteSubstitutionEnabled = false
        text.isAutomaticDashSubstitutionEnabled = false
        text.textContainerInset = NSSize(width: 4, height: 6)
        text.delegate = self
        text.setAccessibilityLabel("Message")
        messageView = text
        scroll.setContentHuggingPriority(.defaultLow, for: .vertical)
        scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 120).isActive = true

        counter = NSTextField(labelWithString: "")
        counter.font = .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        counter.alignment = .right

        let nameLabel = NSTextField(labelWithString: "Name (optional)")
        nameLabel.font = messageLabel.font
        nameField = NSTextField()
        nameField.placeholderString = "Shown next to your message"
        nameField.setAccessibilityLabel("Name, optional")
        nameField.formatter = LengthLimit(maximum: Feedback.maxName)

        spinner = NSProgressIndicator()
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false
        status = NSTextField(wrappingLabelWithString: "")
        status.preferredMaxLayoutWidth = 410
        let statusRow = NSStackView(views: [spinner, status])
        statusRow.alignment = .firstBaseline
        statusRow.spacing = 6

        viewButton = NSButton(title: "View Public Feedback", target: self, action: #selector(viewFeedback))
        viewButton.bezelStyle = .push
        viewButton.toolTip = configuration.feedbackURL?.absoluteString
        viewButton.isEnabled = configuration.feedbackURL != nil
        let close = NSButton(title: "Close", target: self, action: #selector(closeWindow))
        close.keyEquivalent = "\u{1b}"
        sendButton = NSButton(title: "Send", target: self, action: #selector(send))
        sendButton.keyEquivalent = "\r"
        sendButton.keyEquivalentModifierMask = [.command]
        sendButton.toolTip = "Send (⌘Return)"
        let buttons = NSStackView()
        buttons.spacing = 8
        buttons.setViews([viewButton], in: .leading)
        buttons.setViews([close, sendButton], in: .trailing)

        let stack = NSStackView(views: [heading, notice, messageLabel, scroll, counter, nameLabel, nameField, statusRow, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.setCustomSpacing(12, after: notice)
        stack.setCustomSpacing(2, after: scroll)
        stack.setCustomSpacing(10, after: counter)
        stack.setCustomSpacing(12, after: nameField)
        stack.setCustomSpacing(14, after: statusRow)
        stack.edgeInsets = NSEdgeInsets(top: 18, left: 20, bottom: 18, right: 20)
        stack.translatesAutoresizingMaskIntoConstraints = false
        for view in [notice, scroll, counter, nameField, statusRow, buttons] as [NSView] {
            view.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -40).isActive = true
        }

        let content = NSView()
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            stack.topAnchor.constraint(equalTo: content.topAnchor),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
        ])
        window.contentView = content
        window.initialFirstResponder = text

        if configuration.feedbackURL == nil { show(Feedback.Problem.notConfigured.text, tone: .failure) }
        updateCounter()
        return window
    }

    // MARK: Actions

    @objc private func send() {
        guard !sending else { return }
        let message = messageView.string, name = nameField.stringValue
        let id = attempt.id(message: message, name: name)
        switch Feedback.request(message: message, name: name, id: id, configuration: configuration) {
        case .failure(let problem):
            show(problem.text, tone: .failure)
        case .success(let request):
            setSending(true)
            show("Sending…", tone: .neutral)
            Feedback.send(request) { [weak self] outcome in self?.finish(outcome) }
        }
    }

    private func finish(_ outcome: Feedback.Outcome) {
        setSending(false)
        show(outcome.text, tone: outcome.succeeded ? .success : .failure)
        guard outcome.succeeded else { return }
        messageView.string = ""
        messageView.undoManager?.removeAllActions()
        nameField.stringValue = ""
        attempt.reset()
        updateCounter()
    }

    @objc private func viewFeedback() {
        guard let url = configuration.feedbackURL else { return }
        NSWorkspace.shared.open(url)
    }

    @objc private func closeWindow() { window?.performClose(nil) }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        sender.orderOut(nil)
        return false
    }

    func textDidChange(_ notification: Notification) {
        updateCounter()
        if !sending, status.stringValue == Feedback.Problem.emptyMessage.text { show("", tone: .neutral) }
    }

    // MARK: State

    private enum Tone { case neutral, success, failure }

    private func show(_ text: String, tone: Tone) {
        status.stringValue = text
        switch tone {
        case .neutral: status.textColor = .secondaryLabelColor
        case .success: status.textColor = .systemGreen
        case .failure: status.textColor = .systemRed
        }
    }

    private func setSending(_ on: Bool) {
        sending = on
        on ? spinner.startAnimation(nil) : spinner.stopAnimation(nil)
        messageView.isEditable = !on
        nameField.isEnabled = !on
        sendButton.isEnabled = !on && configuration.feedbackURL != nil
    }

    private func updateCounter() {
        let count = Feedback.length(Feedback.trimmed(messageView.string))
        counter.stringValue = "\(count.formatted()) / \(Feedback.maxMessage.formatted())"
        counter.textColor = count > Feedback.maxMessage ? .systemRed : .tertiaryLabelColor
        sendButton.isEnabled = !sending && configuration.feedbackURL != nil
    }
}

/// Stops the name field at the server's limit as it is typed.
private final class LengthLimit: Formatter {
    let maximum: Int
    init(maximum: Int) { self.maximum = maximum; super.init() }
    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override func string(for obj: Any?) -> String? { obj as? String }
    override func getObjectValue(_ obj: AutoreleasingUnsafeMutablePointer<AnyObject?>?, for string: String,
                                 errorDescription error: AutoreleasingUnsafeMutablePointer<NSString?>?) -> Bool {
        obj?.pointee = string as NSString
        return true
    }
    override func isPartialStringValid(_ partialString: String, newEditingString: AutoreleasingUnsafeMutablePointer<NSString?>?,
                                       errorDescription error: AutoreleasingUnsafeMutablePointer<NSString?>?) -> Bool {
        partialString.utf16.count <= maximum
    }
}
