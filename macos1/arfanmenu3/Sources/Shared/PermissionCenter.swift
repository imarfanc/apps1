import AppKit
import ApplicationServices
import Foundation
import IOKit
import Darwin

@_silgen_name("IsSecureEventInputEnabled") private func carbonIsSecureEventInputEnabled() -> Bool

/// Secure Input protects password entry by hiding keyboard events from every
/// other app's event tap, even with Accessibility granted and the taps still
/// enabled, so nothing else can tell. A password box turns it on while it has
/// focus; an app that forgets to turn it off (often loginwindow, after the
/// screen was locked or the Mac woke) leaves it on until it lets go.
enum SecureInput {
    /// What the Popover and Settings say: what is happening, why it matters
    /// here, and what to do, in that order.
    static func diagnostic(enabled: Bool, holder: String?) -> String? {
        guard enabled else { return nil }
        let effect = "While it is on, macOS hides your key presses from ArfanMenu3, so the center switcher and keyboard shortcuts do nothing."
        let name = holder?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if name == "loginwindow" {
            return "macOS Secure Input is stuck on, held by loginwindow (the Mac's login and lock screen). \(effect) To fix it, lock the screen with ⌃⌘Q (Control-Command-Q), then unlock it."
        }
        if !name.isEmpty {
            return "macOS Secure Input is on, held by \(name). \(effect) It is normal while you type in a password box. If it stays on, close any password fields in \(name), turn off Secure Keyboard Entry in its app menu if it has one (Terminal and iTerm do), or quit \(name)."
        }
        return "macOS Secure Input is on. \(effect) It is normal while you type in a password box. If it stays on, close any password fields; if that doesn't help, lock the screen with ⌃⌘Q (Control-Command-Q), then unlock it."
    }

    static func currentDiagnostic() -> String? {
        #if SELFTEST
        return nil // Tests must never depend on the live Mac's password entry.
        #else
        guard carbonIsSecureEventInputEnabled() else { return nil }
        return diagnostic(enabled: true, holder: holderName())
        #endif
    }

    private static func holderName() -> String? {
        let root = IORegistryGetRootEntry(kIOMainPortDefault)
        guard root != 0 else { return nil }
        defer { IOObjectRelease(root) }
        guard let users = IORegistryEntryCreateCFProperty(root, "IOConsoleUsers" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? [[String: Any]] else { return nil }
        // The person at the screen first; another logged-in user's hold is not theirs.
        let ordered = users.filter { $0["kCGSSessionOnConsoleKey"] as? Bool == true } + users.filter { $0["kCGSSessionOnConsoleKey"] as? Bool != true }
        for user in ordered {
            guard let number = user["kCGSSessionSecureInputPID"] as? NSNumber, number.int32Value > 0 else { continue }
            let pid = pid_t(number.int32Value)
            if let name = NSRunningApplication(processIdentifier: pid)?.localizedName, !name.isEmpty { return name }
            var buffer = [CChar](repeating: 0, count: 1024)
            let size = UInt32(buffer.count)
            if proc_name(pid, &buffer, size) > 0 { return String(cString: buffer) }
        }
        return nil
    }
}

/// A permission the Permissions Page sets up.
enum PermissionKind: String, Codable, CaseIterable {
    case accessibility, screenRecording
}

/// A second copy of ArfanMenu3, started with `argument`, that prints what macOS
/// allows and quits. macOS answers Screen Recording once per process, so the
/// running app keeps its launch answer; a fresh process sees a grant made since,
/// which is how the Permissions Page knows a relaunch will finish the job.
enum PermissionProbe {
    static let argument = "--permission-probe"

    struct Reading: Codable, Equatable {
        var accessibility: Bool
        var screenRecording: Bool
    }

    /// In the probe process: print the reading and exit before any app starts.
    static func runIfAsked(arguments: [String] = CommandLine.arguments) {
        guard arguments.dropFirst().contains(argument) else { return }
        let reading = Reading(accessibility: AXIsProcessTrusted(), screenRecording: CGPreflightScreenCaptureAccess())
        if let data = try? JSONEncoder().encode(reading) { FileHandle.standardOutput.write(data) }
        exit(0)
    }

    /// Off the main thread; `done` runs on the main thread, with nil when the probe failed.
    static func read(done: @escaping @MainActor (Reading?) -> Void) {
        guard let executable = Bundle.main.executableURL else {
            Task { @MainActor in done(nil) }
            return
        }
        DispatchQueue.global(qos: .utility).async {
            let process = Process()
            process.executableURL = executable
            process.arguments = [argument]
            let output = Pipe()
            process.standardOutput = output
            process.standardError = FileHandle.nullDevice
            var reading: Reading?
            do {
                try process.run()
                let deadline = Date().addingTimeInterval(3)
                while process.isRunning && Date() < deadline { usleep(20_000) }
                if process.isRunning { process.terminate() }
                else { reading = try? JSONDecoder().decode(Reading.self, from: output.fileHandleForReading.readDataToEndOfFile()) }
            } catch {}
            let result = reading
            Task { @MainActor in done(result) }
        }
    }
}

/// The standalone Permissions window: shown at first launch, and again at any
/// launch where macOS has not allowed ArfanMenu3 to control the Mac.
enum PermissionIntro {
    /// Raise to show the window once more to everyone, after macOS changes how permissions work.
    static let version = 1
    /// What `AppRestart` saves to reopen the standalone window rather than a Settings Page.
    static let windowRoute = "permissions-window"
    private static let key = "permissionsIntroVersion"

    static func shouldShow(accessibilityGranted: Bool, defaults: UserDefaults = .standard) -> Bool {
        !accessibilityGranted || defaults.integer(forKey: key) < version
    }

    static func markShown(defaults: UserDefaults = .standard) { defaults.set(version, forKey: key) }
}

@MainActor
final class PermissionCenter: ObservableObject {
    /// macOS 27.3 split Accessibility in two. Apps that are not assistive
    /// technology, ArfanMenu3 among them, are now allowed under System & App
    /// Protection Override, and macOS no longer shows its own prompt for that
    /// or for Screen Recording, so ArfanMenu3 opens the list in System Settings instead.
    static let splitAccessibility: Bool = {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        return version.majorVersion > 27 || (version.majorVersion == 27 && version.minorVersion >= 3)
    }()

    /// How long after an automatic request (a feature that needed access) another may open anything.
    static let automaticRequestInterval: TimeInterval = 300

    @Published private(set) var accessibilityGranted = AXIsProcessTrusted()
    /// This process's answer, fixed at launch by macOS.
    @Published private(set) var screenRecordingGranted = CGPreflightScreenCaptureAccess()
    /// Allowed in System Settings since launch, but only a relaunch lets this process use it.
    @Published private(set) var waitingForRelaunch: Set<PermissionKind> = []
    @Published private(set) var secureInputDiagnostic: String?
    /// Shows ArfanMenu3's own Permissions window; set by the App Model.
    var showGuide: (() -> Void)?
    private let secureInputRead: () -> String?
    private var timer: Timer?
    /// Where permissions are on screen: the Settings Page, the standalone window, or both.
    enum WatchSource: Hashable { case page, window }
    /// The probe runs only while one of these is on screen.
    private var watchers: Set<WatchSource> = []
    private var probing = false
    private var lastProbe: TimeInterval = 0
    private var lastAutomaticRequest: TimeInterval?
    private static let askedScreenRecordingKey = "screenRecordingAsked"

    init(secureInputRead: @escaping () -> String? = SecureInput.currentDiagnostic) {
        self.secureInputRead = secureInputRead
        secureInputDiagnostic = secureInputRead()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.refresh()
            }
        }
    }

    /// Shared by the timer and tests with an injected Secure Input reading.
    func refresh() {
        let isGranted = AXIsProcessTrusted()
        if isGranted != accessibilityGranted { accessibilityGranted = isGranted }
        if isGranted, waitingForRelaunch.contains(.accessibility) { waitingForRelaunch.remove(.accessibility) }
        let diagnostic = secureInputRead()
        if diagnostic != secureInputDiagnostic { secureInputDiagnostic = diagnostic }
        probeIfNeeded()
    }

    /// The Permissions Page is on screen (or not). While it is, and something
    /// this process cannot use is missing, a fresh process checks every two seconds.
    func setWatching(_ on: Bool, source: WatchSource) {
        if on { watchers.insert(source); lastProbe = 0; probeIfNeeded() } else { watchers.remove(source) }
    }

    private func probeIfNeeded() {
        #if SELFTEST
        return
        #else
        let missing = PermissionKind.allCases.filter { !granted($0) && !waitingForRelaunch.contains($0) }
        let now = ProcessInfo.processInfo.systemUptime
        guard !watchers.isEmpty, !probing, !missing.isEmpty, now - lastProbe >= 2 else { return }
        probing = true; lastProbe = now
        PermissionProbe.read { [weak self] reading in
            guard let self else { return }
            self.probing = false
            guard let reading else { return }
            var waiting = self.waitingForRelaunch
            if reading.accessibility && !self.accessibilityGranted { waiting.insert(.accessibility) }
            if reading.screenRecording && !self.screenRecordingGranted { waiting.insert(.screenRecording) }
            if waiting != self.waitingForRelaunch {
                DebugLog.shared.log("permissions", "allowed since launch, waiting for a relaunch: \(waiting.map(\.rawValue).sorted().joined(separator: ", "))")
                self.waitingForRelaunch = waiting
            }
        }
        #endif
    }

    func granted(_ kind: PermissionKind) -> Bool {
        switch kind {
        case .accessibility: accessibilityGranted
        case .screenRecording: screenRecordingGranted
        }
    }

    /// A feature needed access it does not have. Before macOS 27.3 this shows
    /// macOS's own prompt, as it always has. From 27.3 there is no prompt, so
    /// the Permissions window opens instead, at most once every five minutes.
    func requestAccessibility() {
        guard Self.splitAccessibility else { return promptForAccessibility() }
        let now = ProcessInfo.processInfo.systemUptime
        if let lastAutomaticRequest, now - lastAutomaticRequest < Self.automaticRequestInterval { return }
        lastAutomaticRequest = now
        showGuide?()
    }

    /// The person pressed Allow for Accessibility.
    func askForAccessibility() {
        if Self.splitAccessibility { openAccessibilitySettings() } else { promptForAccessibility() }
    }

    /// The person pressed Allow for Screen Recording. macOS shows its prompt
    /// once per app; after that, and from macOS 27.3, the list opens instead.
    func askForScreenRecording(defaults: UserDefaults = .standard) {
        if Self.splitAccessibility || defaults.bool(forKey: Self.askedScreenRecordingKey) {
            openPrivacySettings(.screenRecording)
        } else {
            defaults.set(true, forKey: Self.askedScreenRecordingKey)
            CGRequestScreenCaptureAccess()
        }
    }

    private func promptForAccessibility() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    func openAccessibilitySettings() {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
        NSWorkspace.shared.open(url)
    }

    func openPrivacySettings(_ pane: PrivacyPane) {
        NSWorkspace.shared.open(pane.url)
    }

    func openKeyboardSettings() {
        let url = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension")!
        NSWorkspace.shared.open(url)
    }

    func openTrackpadSettings() {
        let url = URL(string: "x-apple.systempreferences:com.apple.Trackpad-Settings.extension")!
        NSWorkspace.shared.open(url)
    }
}

/// The app-wide Accessibility messaging timeout. Set on the system-wide
/// element, it applies to every element that has no timeout of its own.
enum AccessibilityTimeout {
    static let standard: Float = 1

    static func install() {
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), standard)
    }
}

/// A list under System Settings › Privacy & Security that the About Page
/// opens, so the app icon can be dragged into it.
/// From macOS 27.3 the Accessibility anchor lands on System & App Protection Override.
enum PrivacyPane: String, CaseIterable {
    case screenRecording
    case accessibility
    case automation

    var url: URL {
        let anchor = switch self {
        case .screenRecording: "Privacy_ScreenCapture"
        case .accessibility: "Privacy_Accessibility"
        case .automation: "Privacy_Automation"
        }
        return URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)")!
    }
}
