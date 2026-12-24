import ApplicationServices
import Foundation

/// What the Debug Page shows: the state MiddleClick depends on, plus the log.
/// It is built on demand rather than carried in the State Snapshot, because
/// only that one page ever asks for it.
struct DebugReport: Codable, Equatable {
    var accessibilityGranted: Bool
    var middleClickEnabled: Bool
    var middleClickRunning: Bool
    var tapEnabled: Bool
    var tapDisableCount: Int
    var systemThreeFingerDrag: Bool
    var trackpadDevices: Int
    var contactFrames: Int
    var secondsSinceLastFrame: Double?
    var streamRestarts: Int
    var trackpadDiagnostic: String?
    var uptime: Double
    var entries: [DebugLog.Entry]
}
