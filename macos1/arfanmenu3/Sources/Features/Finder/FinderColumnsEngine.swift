import Foundation

/// Controls Finder's native filename fitting. Finder owns navigation, resizing,
/// and menu tracking; this engine never posts mouse input or polls windows.
final class FinderColumnsEngine: FeatureEngine {
    private(set) var isRunning = false
    private(set) var diagnostic: String?
    var changed: (() -> Void)?

    struct Environment {
        var supported: () -> Bool = {
            if #available(macOS 26.1, *) { return true }
            return false
        }
        var isEnabled: () -> Bool = FinderColumnPreferences.isEnabled
        var setEnabled: (Bool) -> Bool = FinderColumnPreferences.setEnabled
        /// Finder's setting from before this engine first enabled it, or nil
        /// while the engine does not own the setting.
        var previous: () -> Bool? = {
            let defaults = UserDefaults.standard
            return defaults.bool(forKey: FinderColumnPreferences.managedKey) ? defaults.bool(forKey: FinderColumnPreferences.previousKey) : nil
        }
        var setPrevious: (Bool?) -> Void = {
            UserDefaults.standard.set($0 != nil, forKey: FinderColumnPreferences.managedKey)
            UserDefaults.standard.set($0 ?? false, forKey: FinderColumnPreferences.previousKey)
        }
    }

    private let environment: Environment
    init(environment: Environment = Environment()) { self.environment = environment }

    func start() {
        // Finder's View Options checkbox can turn the setting off behind a
        // running engine, so each sync reads it back and enables it again.
        guard !(isRunning && environment.isEnabled()) else { return }
        guard environment.supported() else {
            setDiagnostic("Automatic column sizing requires macOS 26.1 or later.")
            return
        }
        let previous = environment.previous() ?? environment.isEnabled()
        guard environment.setEnabled(true) else {
            setDiagnostic("Could not enable Finder's automatic column sizing.")
            return
        }
        environment.setPrevious(previous)
        isRunning = true
        setDiagnostic(nil)
    }

    func stop() {
        // A disabled, unused feature must leave Finder's existing setting alone.
        // Ownership is persisted so disabling after an app restart still restores it.
        isRunning = false
        guard let previous = environment.previous() else { setDiagnostic(nil); return }
        guard environment.setEnabled(previous) else {
            setDiagnostic("Could not restore Finder's automatic column sizing.")
            return
        }
        environment.setPrevious(nil)
        setDiagnostic(nil)
    }

    private func setDiagnostic(_ value: String?) {
        guard diagnostic != value else { return }
        diagnostic = value
        changed?()
    }
}

enum FinderColumnPreferences {
    static let domain = "com.apple.finder"
    static let key = "_FXEnableColumnAutoSizing"
    static let managedKey = "finderNativeAutoSizingManaged"
    static let previousKey = "finderNativeAutoSizingPrevious"

    static func isEnabled() -> Bool {
        // Synchronize first so a change made in Finder's View Options is seen.
        CFPreferencesAppSynchronize(domain as CFString)
        return CFPreferencesGetAppBooleanValue(key as CFString, domain as CFString, nil)
    }

    static func setEnabled(_ enabled: Bool) -> Bool {
        // This is the preference changed by Finder's column View Options
        // checkbox “Resize columns to fit filenames”, verified in a live window.
        CFPreferencesSetAppValue(key as CFString, enabled ? kCFBooleanTrue : kCFBooleanFalse, domain as CFString)
        return CFPreferencesAppSynchronize(domain as CFString)
    }
}
