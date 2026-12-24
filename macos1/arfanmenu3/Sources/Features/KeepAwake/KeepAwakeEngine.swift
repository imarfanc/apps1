import Foundation
import IOKit.pwr_mgt

final class KeepAwakeEngine: FeatureEngine {
    private let createAssertion: (String) -> (IOReturn, IOPMAssertionID)
    private let releaseAssertion: (IOPMAssertionID) -> Void
    private let now: () -> TimeInterval
    private var assertions: [IOPMAssertionID] = []
    private var startedAt: TimeInterval?
    private(set) var diagnostic: String?

    var isRunning: Bool { startedAt != nil }
    var elapsedSeconds: TimeInterval {
        guard let startedAt else { return 0 }
        return max(0, now() - startedAt)
    }

    init(createAssertion: @escaping (String) -> (IOReturn, IOPMAssertionID) = { type in
        var id = IOPMAssertionID(0)
        let result = IOPMAssertionCreateWithName(type as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                                "ArfanMenu3 Keep Awake" as CFString, &id)
        return (result, id)
    }, releaseAssertion: @escaping (IOPMAssertionID) -> Void = { _ = IOPMAssertionRelease($0) },
         now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.createAssertion = createAssertion
        self.releaseAssertion = releaseAssertion
        self.now = now
    }

    func start() {
        guard !isRunning else { return }
        diagnostic = nil
        // Do not report running or start the count until both assertions exist.
        for type in [kIOPMAssertionTypePreventUserIdleSystemSleep, kIOPMAssertionTypePreventUserIdleDisplaySleep] {
            let (result, id) = createAssertion(type)
            guard result == kIOReturnSuccess else {
                assertions.forEach(releaseAssertion)
                assertions.removeAll()
                diagnostic = "Could not prevent idle sleep (\(type), IOKit \(result))."
                return
            }
            assertions.append(id)
        }
        startedAt = now()
    }

    func stop() {
        assertions.forEach(releaseAssertion)
        assertions.removeAll()
        startedAt = nil
        diagnostic = nil
    }

    deinit { assertions.forEach(releaseAssertion) }
}
