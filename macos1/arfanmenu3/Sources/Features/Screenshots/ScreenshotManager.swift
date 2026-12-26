import AppKit

/// Screenshots: the hotkey (or the Take Screenshot action) opens the picker,
/// and the shot lands on the clipboard (if Settings says so) and in a card in
/// the corner, which opens the editor. Modelled on Hex's Labs › Screenshots.
///
/// When does it become a file? With Settings' "Save" at Later (the default),
/// a shot waits as `pending` until Save is clicked on the card or in the
/// editor, or the card leaves (by its timer, ✕ keep, or a drag out), or the
/// editor closes. Then it is saved, unless it was copied and "Copy also
/// saves" is off, or it was thrown away. At Right away it is saved at once,
/// as before 1.12.
///
/// It is not an Engine: nothing runs between shots. The Shortcut Engine owns
/// the hotkey, and this owns the surfaces a shot passes through.
@MainActor
final class ScreenshotManager {
    private lazy var picker: ScreenshotPicker = {
        let picker = ScreenshotPicker(pick: { [weak self] in self?.shoot($0, timed: $1) },
                                      scroll: { [weak self] in self?.scroll(rect: $0, displayID: $1) }, cancel: {})
        picker.recentAreas = { [weak self] in self?.recentAreas ?? [] }
        picker.options = { [weak self] in self?.options() ?? ScreenshotOptions() }
        return picker
    }()
    /// The scrolling capture under way, from the picker's S mode.
    private var scrolling: ScrollingCapture?
    /// The timer's countdown before a timed shot (the picker's T).
    private let countdown = ScreenshotCountdown()
    /// Where the last areas are kept; injected by the self-test.
    var recentDefaults: UserDefaults = .standard
    /// The last areas shot, newest first, for the picker's L.
    private(set) lazy var recentAreas: [ScreenshotRecentArea] = ScreenshotRecentArea.load(recentDefaults)
    private let thumbnail = ScreenshotThumbnail()
    private let editor = ScreenshotEditor()
    /// Where shots are saved: the folder setting, read at each shot.
    var folder: () -> URL = { ScreenshotFiles.desktop }
    /// The name, format and card settings, read at each shot.
    var options: () -> ScreenshotOptions = { ScreenshotOptions() }
    /// After each saved shot, with its file.
    var didSave: ((URL) -> Void)?
    /// After ✕ moved a shot's file to the Trash.
    var didTrash: ((URL) -> Void)?
    /// A shot that failed, with why.
    var didFail: ((String) -> Void)?
    /// The last saved file, for the Page's Reveal button.
    private(set) var lastFile: URL?
    /// The clipboard's change count after the last shot was copied, so a
    /// trashed file can be taken off the clipboard only if nothing replaced it.
    private var copiedChangeCount: Int?

    /// A shot taken but not saved yet: its picture, the name it will be saved
    /// under, and whether Copy was used on it.
    struct Pending {
        let id = UUID()
        var shot: Screenshot
        var base: String
        var copied = false
    }
    private(set) var pending: Pending?

    init() {
        thumbnail.open = { [weak self] shot, file in
            guard let self else { return }
            self.editor.open(shot, file: file, pendingBase: file == nil ? self.pending?.base : nil)
        }
        thumbnail.discard = { [weak self] shot, file in
            guard let self else { return }
            self.discardSound()
            if let file { self.trash(shot, file) } else { self.pending = nil }
        }
        thumbnail.settle = { [weak self] in self?.settlePending() }
        thumbnail.copy = { [weak self] shot, file in self?.copyPressed(shot, file: file) }
        thumbnail.save = { [weak self] in
            guard let self, self.savePending() != nil else { return }
            if self.options().plays(.save) { ScreenshotSound.play(.save) }
        }
        thumbnail.fileForDrag = { [weak self] in self?.thumbnail.file ?? self?.savePending() }
        editor.folder = { [weak self] in self?.folder() ?? ScreenshotFiles.desktop }
        editor.options = { [weak self] in self?.options() ?? ScreenshotOptions() }
        editor.discard = { [weak self] shot, file in
            guard let self else { return }
            self.thumbnail.close(animated: false)
            self.discardSound()
            if let file { self.trash(shot, file) } else { self.pending = nil }
        }
        editor.didSaveFirst = { [weak self] file in
            guard let self else { return }
            self.pending = nil
            self.saved(file)
        }
        editor.didCopy = { [weak self] edited in self?.copied(edited) }
        editor.didClose = { [weak self] in self?.settlePending() }
    }

    /// Saves the pending shot (or `edited` in its place) and forgets it.
    /// Returns the file, or nil if there was nothing to save or it failed.
    @discardableResult
    private func savePending(_ edited: Screenshot? = nil) -> URL? {
        guard let pending else { return thumbnail.file }
        self.pending = nil
        do {
            let file = try ScreenshotFiles.save(edited ?? pending.shot, in: folder(), base: pending.base, format: options().format)
            saved(file)
            // The clipboard offers the file too, if it still holds this shot.
            if NSPasteboard.general.changeCount == copiedChangeCount { copiedChangeCount = ScreenshotFiles.copy(edited ?? pending.shot, file: file) }
            thumbnail.didSave(file)
            editor.didSaveElsewhere(file)
            return file
        } catch {
            didFail?("The screenshot could not be saved: \(error.localizedDescription)")
            return nil
        }
    }

    /// The Discard sound, when a shot is thrown away by Trash or ✕.
    private func discardSound() {
        if options().plays(.discard) { ScreenshotSound.play(.discard) }
    }

    private func saved(_ file: URL) {
        lastFile = file
        didSave?(file)
    }

    /// The card left, ✕ kept it, or the editor closed: save the pending shot,
    /// unless it was copied and Copy doesn't save.
    func settlePending() {
        guard let pending else { return }
        // The editor has it open: it settles when the editor closes.
        if editor.isShowing(pending.shot) { return }
        if pending.copied && !options().saveAfterCopy { self.pending = nil; return }
        savePending()
    }

    /// Copy on the card: the shot goes on the clipboard with the tick, and the card closes.
    private func copyPressed(_ shot: Screenshot, file: URL?) {
        copiedChangeCount = ScreenshotFiles.copy(shot, file: file)
        if options().plays(.copy) { ScreenshotSound.play(.copy) }
        thumbnail.close()
        guard pending != nil else { return }
        if options().saveAfterCopy { savePending() } else { pending = nil }
    }

    /// The editor's Copy was used, with `edited`. If Copy also saves, the shot
    /// (as edited) is saved now; otherwise it is only marked, and closing the
    /// editor drops it.
    private func copied(_ edited: Screenshot) {
        guard pending != nil else { return }
        if options().saveAfterCopy { savePending(edited) } else { pending?.copied = true }
    }

    /// Unlike a repeated hotkey, an external picker request must not finish
    /// a scroll, cancel a countdown or settle the previous shot.
    var busy: Bool {
        picker.isOpen || scrolling != nil || countdown.isRunning || pending != nil || thumbnail.isVisible || editor.isOpen
    }

    /// Opens the picker, unless it is open (then it closes, as a second press
    /// of a panel's hotkey does) or Screen Recording is missing (then macOS
    /// is asked, and System Settings opens if it has said no before).
    func start() {
        if picker.isOpen { picker.dismiss(); return }
        // During a scrolling capture the hotkey again means Done.
        if let scrolling { scrolling.done(); return }
        // During a countdown it means stop.
        if countdown.isRunning { countdown.cancel(); return }
        guard ScreenshotCapture.hasPermission else {
            if !ScreenshotCapture.requestPermission() { ScreenshotCapture.openPrivacySettings() }
            didFail?("ArfanMenu3 needs Screen Recording permission to take screenshots. Turn it on in System Settings, then restart ArfanMenu3.")
            return
        }
        thumbnail.close(animated: false)
        settleForNewShot()
        picker.open()
    }

    /// The picker chose `target`: shoot it now, or after the countdown.
    private func shoot(_ target: ScreenshotTarget, timed: Bool) {
        if case .area(let rect, let displayID) = target { remember(rect, displayID: displayID) }
        guard timed else { return shoot(target) }
        let area: CGRect?
        switch target {
        case .area(let rect, _): area = rect
        case .window: area = nil
        }
        let pointer = NSEvent.mouseLocation
        let screen = area.flatMap { rect in NSScreen.screens.first { $0.frame.intersects(rect) } }
            ?? NSScreen.screens.first { $0.frame.contains(pointer) } ?? NSScreen.main
        guard let screen else { return shoot(target) }
        countdown.start(seconds: options().timerSeconds, around: area, on: screen) { [weak self] in self?.shoot(target) }
    }

    /// Keeps an area for L, unless it is a whole display (a click) or L is off.
    func remember(_ rect: CGRect, displayID: CGDirectDisplayID) {
        let display = NSScreen.screens.first { $0.screenshotDisplayID == displayID }
        guard rect != display?.frame else { return }
        recentAreas = ScreenshotRecentArea.adding(ScreenshotRecentArea(rect: rect, displayID: displayID), to: recentAreas,
                                                  limit: options().recentAreas)
        ScreenshotRecentArea.save(recentAreas, recentDefaults)
    }

    private func shoot(_ target: ScreenshotTarget) {
        // The picker never takes the focus, so the front app is the one you were in.
        let app = Self.appName(for: target)
        // Give the window server a moment to take the picker off the screen.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
            ScreenshotCapture.take(target) { result in
                guard let self else { return }
                switch result {
                case .success(let shot): self.finish(shot, app: app)
                case .failure(let error): self.didFail?(error.localizedDescription)
                }
            }
        }
    }

    /// The picker's S mode picked `rect`: shoot it while it scrolls, then
    /// treat the stitched picture like any other shot.
    private func scroll(rect: CGRect, displayID: CGDirectDisplayID) {
        remember(rect, displayID: displayID)
        let app = NSWorkspace.shared.frontmostApplication?.localizedName
        let capture = ScrollingCapture(rect: rect, displayID: displayID, finish: { [weak self] shot in
            self?.scrolling = nil
            if let shot { self?.finish(shot, app: app) }
        }, fail: { [weak self] problem in
            self?.scrolling = nil
            self?.didFail?(problem)
        })
        scrolling = capture
        capture.start()
    }

    /// The app a shot shows, for {app} in the file name: a window's owner,
    /// or the front app for an area.
    static func appName(for target: ScreenshotTarget) -> String? {
        if case .window(let id) = target,
           let info = CGWindowListCopyWindowInfo([.optionIncludingWindow], id) as? [[String: Any]],
           let owner = info.first?[kCGWindowOwnerName as String] as? String {
            return owner
        }
        return NSWorkspace.shared.frontmostApplication?.localizedName
    }

    /// A shot still waiting when the next one starts is settled first, even
    /// if the editor shows it (the editor then saves its edits beside it).
    private func settleForNewShot() {
        guard let pending else { return }
        if pending.copied && !options().saveAfterCopy { self.pending = nil; return }
        savePending()
    }

    private func finish(_ shot: Screenshot, app: String?) {
        let options = options()
        if options.plays(.shot) { ScreenshotSound.play(.shot) }
        settleForNewShot()
        let base = ScreenshotFiles.baseName(options.fileName, at: Date(), app: app)
        var file: URL?
        if options.saveWhen == .atOnce {
            do {
                file = try ScreenshotFiles.save(shot, in: folder(), base: base, format: options.format)
            } catch {
                didFail?("The screenshot could not be saved: \(error.localizedDescription)")
            }
        } else {
            pending = Pending(shot: shot, base: base)
        }
        copiedChangeCount = options.copyEachShot ? ScreenshotFiles.copy(shot, file: file) : nil
        if let file { saved(file) }
        thumbnail.show(shot, file: file, options: options)
    }

    /// ✕ chose Move to Trash: the file goes to the Trash, where Put Back can
    /// restore it. The clipboard keeps the picture but no longer offers the file.
    private func trash(_ shot: Screenshot, _ file: URL) {
        do {
            try FileManager.default.trashItem(at: file, resultingItemURL: nil)
        } catch {
            didFail?("The screenshot could not be moved to the Trash: \(error.localizedDescription)")
            return
        }
        if NSPasteboard.general.changeCount == copiedChangeCount { copiedChangeCount = ScreenshotFiles.copy(shot, file: nil) }
        if lastFile == file { lastFile = nil }
        didTrash?(file)
    }
}
