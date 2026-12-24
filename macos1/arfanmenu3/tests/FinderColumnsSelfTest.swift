#if SELFTEST
import Foundation

enum FinderColumnsSelfTest {
    @MainActor
    static func run() -> [String] {
        var failures: [String] = []
        func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
            if !condition() { failures.append("Finder columns: " + message) }
        }
        let suite = "FinderColumnsTest." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        expect(!settings.finderAutoFitColumnsEnabled, "starts opt-in")
        settings[.finderAutoFitColumnsEnabled] = true
        expect(AppSettings(defaults: defaults).finderAutoFitColumnsEnabled, "persists the enabled choice")
        settings[.finderAutoFitColumnsEnabled] = false
        expect(!AppSettings(defaults: defaults).finderAutoFitColumnsEnabled, "preserves an explicit disabled choice")
        expect((try? BridgeRequest.decode(type: "settings.set", payload: ["key": "finderAutoFitColumnsEnabled", "value": true])) != nil,
               "accepts the boolean toggle through the bridge")
        expect((try? BridgeRequest.decode(type: "settings.set", payload: ["key": "finderAutoFitColumnsEnabled", "value": "true"])) == nil,
               "rejects a mistyped toggle")
        expect(MainWindow.routes.contains("finder"), "Finder settings can be navigated to")

        // Isolated preference backend: never changes the real Finder domain.
        var supported = false
        var succeeds = true
        var finderValue = false
        var writes: [Bool] = []
        var environment = FinderColumnsEngine.Environment()
        environment.supported = { supported }
        environment.isEnabled = { finderValue }
        environment.setEnabled = { enabled in
            writes.append(enabled)
            if succeeds { finderValue = enabled }
            return succeeds
        }
        environment.previous = {
            defaults.bool(forKey: FinderColumnPreferences.managedKey) ? defaults.bool(forKey: FinderColumnPreferences.previousKey) : nil
        }
        environment.setPrevious = {
            defaults.set($0 != nil, forKey: FinderColumnPreferences.managedKey)
            defaults.set($0 ?? false, forKey: FinderColumnPreferences.previousKey)
        }
        let engine = FinderColumnsEngine(environment: environment)
        engine.stop()
        expect(writes.isEmpty, "an unused disabled feature preserves Finder's existing native setting")
        engine.start()
        expect(!engine.isRunning && engine.diagnostic != nil && writes.isEmpty,
               "unsupported Finder versions do not receive synthetic clicks or preference writes")
        supported = true
        engine.start()
        engine.start()
        expect(engine.isRunning && engine.diagnostic == nil && writes == [true],
               "enables native fitting once without Accessibility or window polling")
        expect(environment.previous() == false, "remembers ownership and Finder's earlier setting across app restarts")
        finderValue = false
        engine.start()
        expect(writes == [true, true] && finderValue && environment.previous() == false,
               "a sync enables fitting again after Finder's own checkbox turned it off")
        engine.stop()
        engine.stop()
        expect(!engine.isRunning && writes == [true, true, false] && environment.previous() == nil,
               "disabling turns native fitting off once and releases ownership")

        engine.start()
        let restarted = FinderColumnsEngine(environment: environment)
        restarted.stop()
        expect(writes == [true, true, false, true, false] && environment.previous() == nil,
               "a disabled feature after restart turns off its previously managed setting")

        finderValue = true
        let preset = FinderColumnsEngine(environment: environment)
        preset.start()
        expect(preset.isRunning && environment.previous() == true, "records a setting the user had already enabled in Finder")
        preset.stop()
        expect(finderValue && environment.previous() == nil, "disabling restores a setting that was on before the feature was used")
        finderValue = false

        succeeds = false
        let failed = FinderColumnsEngine(environment: environment)
        failed.start()
        expect(!failed.isRunning && failed.diagnostic != nil && environment.previous() == nil,
               "failed enabling reports an error without claiming ownership")
        succeeds = true
        failed.start()
        expect(failed.isRunning && failed.diagnostic == nil && environment.previous() == false,
               "a later sync can recover a failed native preference write")
        succeeds = false
        failed.stop()
        expect(!failed.isRunning && failed.diagnostic != nil && environment.previous() == false,
               "failed disabling retains ownership so a later sync can recover")
        succeeds = true
        failed.stop()
        expect(failed.diagnostic == nil && environment.previous() == nil, "a later stop retries and completes disabling")
        return failures
    }
}
#endif
