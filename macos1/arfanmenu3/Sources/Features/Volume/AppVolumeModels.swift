import Foundation

/// One app's saved volume, kept by bundle identifier so it applies again the
/// next time the app makes sound, after a quit or a restart.
struct AppVolumeSetting: Codable, Equatable {
    static let defaultsKey = "appVolumes"
    /// More than this many saved apps is a corrupt or hostile list, not a choice.
    static let maximumCount = 200

    var bundleID: String
    var name: String
    /// 0 to 100. 100 leaves the app alone.
    var volume: Int
    var muted: Bool

    var isValid: Bool {
        !bundleID.isEmpty && bundleID.count <= 512 && !name.isEmpty && name.count <= 256 && (0...100).contains(volume)
    }

    /// The slider is perceptual rather than linear: halfway is a quarter of
    /// the signal, which sounds about half as loud.
    var gain: Float { muted ? 0 : Float(volume * volume) / 10_000 }

    /// Only an app turned down or muted is tapped. At 100% nothing touches its
    /// audio at all.
    var needsTap: Bool { muted || volume < 100 }

    static func isValid(_ list: [AppVolumeSetting]) -> Bool {
        list.count <= maximumCount && list.allSatisfy(\.isValid)
            && Set(list.map { $0.bundleID.lowercased() }).count == list.count
    }
}

/// A running regular app that holds at least one Core Audio connection: the
/// only kind of app whose volume can be changed. Helper processes (a browser's
/// renderers, WebKit's GPU process) are billed to the app that owns them.
struct AudioApp: Equatable {
    var bundleID: String
    var name: String
    var pid: pid_t
    /// Every Core Audio process object the app owns, sorted, so a tap can be
    /// compared with the app it was built for.
    var processObjects: [UInt32]
    /// Sending audio to an output right now.
    var playing: Bool
}

/// What the Engine must do so that every app has the tap its setting asks
/// for. Pure, so the self-test can check it without touching audio hardware.
enum AppVolumePlan {
    struct Tap: Equatable {
        var bundleID: String
        var processObjects: [UInt32]
        var outputUID: String
    }

    enum Step: Equatable {
        /// Build a tap for this app at this gain.
        case create(Tap, gain: Float)
        /// The tap fits; only its gain moves, which needs no rebuild.
        case setGain(bundleID: String, gain: Float)
        /// Destroy this app's tap.
        case remove(bundleID: String)
    }

    /// `existing` is keyed by lowercased bundle identifier. `failed` holds apps
    /// whose tap macOS refused, so they are not retried on every refresh.
    static func steps(apps: [AudioApp], settings: [AppVolumeSetting], existing: [String: Tap],
                      outputUID: String?, failed: Set<String>) -> [Step] {
        var steps: [Step] = []
        var wanted: Set<String> = []
        let saved = Dictionary(settings.map { ($0.bundleID.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
        for app in apps {
            let key = app.bundleID.lowercased()
            guard let setting = saved[key], setting.needsTap, let outputUID, !app.processObjects.isEmpty,
                  !failed.contains(key) else { continue }
            wanted.insert(key)
            let tap = Tap(bundleID: key, processObjects: app.processObjects, outputUID: outputUID)
            if existing[key] == tap {
                steps.append(.setGain(bundleID: key, gain: setting.gain))
            } else {
                if existing[key] != nil { steps.append(.remove(bundleID: key)) }
                steps.append(.create(tap, gain: setting.gain))
            }
        }
        for key in existing.keys.sorted() where !wanted.contains(key) { steps.append(.remove(bundleID: key)) }
        return steps
    }
}
