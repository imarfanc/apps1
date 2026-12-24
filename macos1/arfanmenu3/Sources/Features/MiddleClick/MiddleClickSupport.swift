import Foundation

/// What an incoming physical trackpad press should become.
enum MiddleClickAction: Equatable {
    case transform
    case passThrough
    /// A second click right on the heels of a transformed one — tap-to-click
    /// synthesizes an extra click as three fingers release. Passing it through
    /// would act as a left click; transforming it would fire the middle click
    /// twice. It is dropped.
    case swallow
}

/// The decision, kept apart from the engine so it can be reasoned about and
/// tested without a trackpad.
enum MiddleClickSupport {
    /// How recent the last contact frame must be to describe "now". Frames
    /// stream continuously while fingers touch, so an older one means the
    /// fingers have already lifted.
    static let fingerFreshness: TimeInterval = 0.25

    /// How long the three fingers must have been down before the press. A
    /// click that arrives with the third finger's touchdown is tap-to-click,
    /// not a press: a real press needs the fingers resting while force builds.
    static let minimumSettle: TimeInterval = 0.03

    /// When the hand rolls onto the third finger, the first two may already
    /// be supporting the press. Require a steady pair for 50 ms and at least
    /// two real three-contact frames about one 120 Hz frame apart.
    static let minimumPairRest: TimeInterval = 0.05
    static let minimumOverlap: TimeInterval = 0.008

    struct RestingPair {
        let first: MTPoint
        let second: MTPoint
        let since: TimeInterval

        /// Device order can change as the third finger arrives. Match two
        /// distinct pads near the original positions, regardless of angle.
        func matches(_ points: [MTPoint]) -> Bool {
            let tolerance: Float = 0.035
            for i in points.indices where hypot(points[i].x - first.x, points[i].y - first.y) <= tolerance {
                for j in points.indices where j != i {
                    if hypot(points[j].x - second.x, points[j].y - second.y) <= tolerance { return true }
                }
            }
            return false
        }
    }

    /// Window after a transformed click in which another qualifying click is
    /// treated as a synthesizer bounce.
    static let repeatGuard: TimeInterval = 0.30

    /// How long the contact count may stray from three without ending the
    /// rest. Fingers set down unevenly or with the hand turned flicker: two
    /// pads merge for a frame as force builds, or a fourth contact (the thumb,
    /// the edge of the palm) grazes the glass and leaves. A few frames of that
    /// must not restart the settle time, nor turn the press into a left click.
    static let contactGlitch: TimeInterval = 0.06

    /// How far the contacts' centroid may have moved over the last 0.1 to 0.2
    /// seconds, in trackpad widths. Fingers pressing in place shift by a
    /// fraction of this as their pads flatten; a three-finger swipe covers it
    /// several times over. A distance, so it is the same at any hand angle.
    static let maximumTravel: Float = 0.08

    /// - Parameters:
    ///   - fingerCount: Contacts touching the glass in the latest frame.
    ///   - sinceThreeFingers: Time since the last frame with exactly three.
    ///   - recentTravel: The centroid's recent movement while three were down.
    static func action(fingerCount: Int,
                       frameAge: TimeInterval,
                       settledFor: TimeInterval,
                       sinceThreeFingers: TimeInterval?,
                       recentTravel: Float,
                       confirmedRoll: Bool = false,
                       sinceLastTransformEnd: TimeInterval?,
                       threeFingerDragEnabled: Bool) -> MiddleClickAction {
        // The system's three-finger drag owns three-finger contact and
        // synthesizes clicks from it that are indistinguishable from a press,
        // so the feature stands down rather than firing falsely.
        guard !threeFingerDragEnabled else { return .passThrough }
        guard frameAge >= 0, frameAge <= fingerFreshness else { return .passThrough }
        // Two or four contacts only count as the three they just were.
        let flickering = (2...4).contains(fingerCount) && sinceThreeFingers.map { $0 >= 0 && $0 <= contactGlitch } == true
        guard fingerCount == 3 || flickering else { return .passThrough }
        if let sinceLastTransformEnd, sinceLastTransformEnd >= 0, sinceLastTransformEnd < repeatGuard {
            return .swallow
        }
        guard settledFor >= minimumSettle || (fingerCount == 3 && confirmedRoll),
              recentTravel < maximumTravel else { return .passThrough }
        return .transform
    }

    /// macOS's own three-finger drag, read from both trackpad domains.
    static func systemThreeFingerDragEnabled() -> Bool {
        boolPreference("TrackpadThreeFingerDrag", domain: "com.apple.AppleMultitouchTrackpad")
            || boolPreference("TrackpadThreeFingerDrag", domain: "com.apple.driver.AppleBluetoothMultitouch.trackpad")
    }

    private static func boolPreference(_ key: String, domain: String) -> Bool {
        guard let value = CFPreferencesCopyAppValue(key as CFString, domain as CFString) else { return false }
        return (value as? NSNumber)?.boolValue ?? false
    }
}
