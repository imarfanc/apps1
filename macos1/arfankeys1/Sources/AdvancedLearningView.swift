import AppKit
import UniformTypeIdentifiers

/// An inspectable local model, with explicit pause and erasure controls.
final class AdvancedLearningView: NSView {
    private let settings: Settings
    private let vocabulary: LearnedVocabulary
    var onChange: (() -> Void)?
    var onResize: (() -> Void)?
    private let learning = NSButton(checkboxWithTitle: "Learn words and word sequences as I type", target: nil, action: nil)
    private let summary = NSTextField(wrappingLabelWithString: "")
    private let sections = NSSegmentedControl(labels: ["Words", "Sequences", "Raw JSON"], trackingMode: .selectOne, target: nil, action: nil)
    private let dataView = NSTextView()
    private let forgetField = NSTextField()
    private let status = NSTextField(wrappingLabelWithString: "")
    private let includeUsage = NSButton(checkboxWithTitle: "Include all-time usage", target: nil, action: nil)
    private let transferStatus = NSTextField(wrappingLabelWithString: "JSON backup: learned data and optional usage. API keys and settings are excluded.")

    init(settings: Settings, vocabulary: LearnedVocabulary) {
        self.settings = settings
        self.vocabulary = vocabulary
        super.init(frame: .zero)
        learning.target = self
        learning.action = #selector(toggleLearning)
        let note = NSTextField(wrappingLabelWithString: "Local, non-LLM learning uses completed words and two-/three-word sequences. No full sentences, app names or keystroke log are saved. Secure fields and this app’s own fields are excluded. Pausing stops new learning; saved words remain available until deleted.")
        note.font = .systemFont(ofSize: 11)
        note.textColor = .secondaryLabelColor
        note.preferredMaxLayoutWidth = 472
        let sharing = NSTextField(wrappingLabelWithString: "Local predictions work with AI off. When a cloud provider is on, the current context and shortlisted learned words can be sent to it. The full learned-data file is never uploaded.")
        sharing.font = .systemFont(ofSize: 11)
        sharing.textColor = .secondaryLabelColor
        sharing.preferredMaxLayoutWidth = 472
        summary.font = .systemFont(ofSize: 12, weight: .medium)
        sections.selectedSegment = 0
        sections.target = self
        sections.action = #selector(refresh)
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.heightAnchor.constraint(equalToConstant: 220).isActive = true
        dataView.isEditable = false
        dataView.isSelectable = true
        dataView.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        dataView.textContainerInset = NSSize(width: 8, height: 8)
        dataView.isVerticallyResizable = true
        dataView.isHorizontallyResizable = false
        dataView.autoresizingMask = [.width]
        dataView.textContainer?.widthTracksTextView = true
        scroll.documentView = dataView
        forgetField.placeholderString = "Word to forget"
        forgetField.widthAnchor.constraint(equalToConstant: 170).isActive = true
        let forget = NSButton(title: "Forget Word", target: self, action: #selector(forgetWord))
        let clear = NSButton(title: "Clear All…", target: self, action: #selector(clearAll))
        let reload = NSButton(title: "Refresh", target: self, action: #selector(refresh))
        let actions = NSStackView(views: [forgetField, forget, clear, reload])
        actions.spacing = 8
        let export = NSButton(title: "Export…", target: self, action: #selector(exportData))
        let importButton = NSButton(title: "Import…", target: self, action: #selector(importData))
        includeUsage.state = .on
        includeUsage.toolTip = "Include usage totals when exporting or importing. This session's counters are unchanged."
        let transfers = NSStackView(views: [export, importButton, includeUsage])
        transfers.spacing = 8
        transferStatus.font = .systemFont(ofSize: 10)
        transferStatus.textColor = .secondaryLabelColor
        transferStatus.preferredMaxLayoutWidth = 472
        status.font = .systemFont(ofSize: 10)
        status.textColor = .secondaryLabelColor
        status.preferredMaxLayoutWidth = 472
        let stack = NSStackView(views: [learning, note, sharing, summary, sections, scroll, actions, transfers, transferStatus, status])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor), stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor), stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            scroll.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])
        refresh()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    @objc func refresh() {
        learning.state = settings.learnWords ? .on : .off
        let saved = vocabulary.snapshot
        summary.stringValue = "\(settings.learnWords ? "Learning on" : "Learning paused") · \(saved.words.count) words · \(saved.sequences.count) sequences"
        if sections.selectedSegment == 2 {
            dataView.string = vocabulary.rawJSON()
        } else {
            let entries = sections.selectedSegment == 0 ? saved.words : saved.sequences
            let rows = entries.values.sorted { $0.count == $1.count ? $0.text < $1.text : $0.count > $1.count }
            dataView.string = rows.isEmpty ? "Nothing learned yet. Completed words typed while the keyboard and suggestions are visible will appear here.\n\nThe bundled starter vocabulary is separate and is not counted as your data."
                : "COUNT  WORD / SEQUENCE  ·  LAST USED\n\n" + rows.map {
                    "\($0.count)  \($0.text)  ·  \($0.lastUsed.formatted(date: .abbreviated, time: .shortened))"
                }.joined(separator: "\n")
        }
        dataView.textColor = .labelColor
        status.stringValue = vocabulary.problem ?? vocabulary.url.map { "Stored on this Mac: \($0.path)\nLimit: 5,000 words and 12,000 sequences; oldest entries are pruned." } ?? "Preview data in memory only."
    }
    @objc private func toggleLearning() { settings.learnWords = learning.state == .on; refresh() }

    @objc private func exportData() {
        guard let window else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "ArfanKeys1-data-\(exportDay()).json"
        panel.message = "Export learned words, sequences, and optional all-time usage. API keys and settings are excluded."
        let usage = includeUsage.state == .on
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let self, let url = panel.url else { return }
            do {
                let backup = DataBackup(vocabulary: self.vocabulary, settings: self.settings, includeUsage: usage)
                try backup.write(to: url)
                self.transferStatus.stringValue = "Exported \(backup.learned.words.count) words and \(backup.learned.sequences.count) sequences\(usage ? " with all-time usage" : "") to \(url.lastPathComponent)."
                self.onResize?()
            } catch { self.showTransferError(error) }
        }
    }

    @objc private func importData() {
        guard let window else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.message = "Choose an ArfanKeys1 data backup or learned-words.json file."
        let usage = includeUsage.state == .on
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let self, let url = panel.url else { return }
            do {
                let backup = try DataBackup.read(from: url)
                // The file sheet must finish closing before presenting the import preview.
                DispatchQueue.main.async { self.confirmImport(backup, includeUsage: usage) }
            } catch { DispatchQueue.main.async { self.showTransferError(error) } }
        }
    }

    private func confirmImport(_ backup: DataBackup, includeUsage: Bool) {
        guard let window else { return }
        let alert = NSAlert()
        alert.messageText = "Import learned data?"
        let usage = includeUsage && backup.usageTotals != nil
            ? "All-time usage for \(backup.usageTotals!.count) providers will also be merged, keeping the higher total for each counter."
            : "Usage totals will stay unchanged."
        alert.informativeText = "\(backup.learned.words.count) words and \(backup.learned.sequences.count) sequences. New entries are added; existing entries keep the higher count and newest timestamp.\n\n\(usage) Reimporting the same file does not double-count. Separate devices' counts are not added together. Current-session usage stays unchanged.\n\nThe usual limits apply; the oldest entries are pruned if needed."
        alert.addButton(withTitle: "Import")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: window) { [weak self] result in
            guard result == .alertFirstButtonReturn, let self else { return }
            do {
                try backup.apply(to: self.vocabulary, settings: self.settings, includeUsage: includeUsage)
                self.onChange?()
                self.refresh()
                self.transferStatus.stringValue = "Import complete. \(self.vocabulary.snapshot.words.count) words and \(self.vocabulary.snapshot.sequences.count) sequences stored\(includeUsage && backup.usageTotals != nil ? "; all-time usage merged" : "")."
                self.onResize?()
            } catch { DispatchQueue.main.async { self.showTransferError(error) } }
        }
    }

    private func showTransferError(_ error: Error) {
        guard let window else { return }
        let alert = NSAlert()
        alert.messageText = "Could not transfer data"
        alert.informativeText = (error as? LayoutError)?.description ?? error.localizedDescription
        alert.beginSheetModal(for: window)
    }

    @objc private func forgetWord() {
        vocabulary.remove(word: forgetField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines))
        vocabulary.flush()
        forgetField.stringValue = ""
        onChange?()
        refresh()
    }
    @objc private func clearAll() {
        guard let window else { return }
        let alert = NSAlert()
        alert.messageText = "Clear all learned words and sequences?"
        alert.informativeText = "This deletes your local learning history. Bundled words and API keys are unchanged."
        alert.addButton(withTitle: "Clear All")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: window) { [weak self] result in
            guard result == .alertFirstButtonReturn, let self else { return }
            self.vocabulary.clear()
            self.onChange?()
            self.refresh()
        }
    }
}
