import CoreAudio
import Foundation

/// Per-app volume without touching the Mac's audio: the saved model, the
/// plan that decides which taps exist, the render callback on synthetic
/// buffers, the bridge requests, and the snapshot section.
@MainActor
enum AppVolumeSelfTest {
    static func run() -> [String] {
        var failures: [String] = []
        func expect(_ value: @autoclosure () -> Bool, _ message: String) { if !value() { failures.append(message) } }

        // --- The saved setting -----------------------------------------------
        let music = AppVolumeSetting(bundleID: "com.apple.Music", name: "Music", volume: 50, muted: false)
        expect(music.isValid && music.needsTap, "a turned-down app is valid and needs a tap")
        expect(abs(music.gain - 0.25) < 0.0001, "halfway on the slider is a quarter of the signal")
        expect(!AppVolumeSetting(bundleID: "a.b", name: "A", volume: 100, muted: false).needsTap, "an app at 100% is never tapped")
        expect(AppVolumeSetting(bundleID: "a.b", name: "A", volume: 100, muted: true).needsTap
               && AppVolumeSetting(bundleID: "a.b", name: "A", volume: 100, muted: true).gain == 0, "a muted app is tapped at zero gain")
        expect(!AppVolumeSetting(bundleID: "a.b", name: "A", volume: 101, muted: false).isValid, "a volume above 100 is invalid")
        expect(!AppVolumeSetting.isValid([music, AppVolumeSetting(bundleID: "COM.APPLE.MUSIC", name: "Music", volume: 10, muted: false)]),
               "one app cannot be saved twice")

        // --- The plan ----------------------------------------------------------
        let app = AudioApp(bundleID: "com.apple.Music", name: "Music", pid: 10, processObjects: [41, 42], playing: true)
        let other = AudioApp(bundleID: "org.example.Quiet", name: "Quiet", pid: 11, processObjects: [50], playing: false)
        let tap = AppVolumePlan.Tap(bundleID: "com.apple.music", processObjects: [41, 42], outputUID: "speakers")
        expect(AppVolumePlan.steps(apps: [app, other], settings: [music], existing: [:], outputUID: "speakers", failed: [])
               == [.create(tap, gain: music.gain)], "only the turned-down app gets a tap")
        expect(AppVolumePlan.steps(apps: [app], settings: [music], existing: ["com.apple.music": tap], outputUID: "speakers", failed: [])
               == [.setGain(bundleID: "com.apple.music", gain: music.gain)], "a fitting tap only changes its gain")
        let newHelper = AudioApp(bundleID: "com.apple.Music", name: "Music", pid: 10, processObjects: [41, 42, 43], playing: true)
        expect(AppVolumePlan.steps(apps: [newHelper], settings: [music], existing: ["com.apple.music": tap], outputUID: "speakers", failed: [])
               == [.remove(bundleID: "com.apple.music"),
                   .create(.init(bundleID: "com.apple.music", processObjects: [41, 42, 43], outputUID: "speakers"), gain: music.gain)],
               "a new audio process for the app rebuilds its tap")
        expect(AppVolumePlan.steps(apps: [app], settings: [music], existing: ["com.apple.music": tap], outputUID: "headphones", failed: []).first
               == .remove(bundleID: "com.apple.music"), "a new output device rebuilds the tap on it")
        expect(AppVolumePlan.steps(apps: [], settings: [music], existing: ["com.apple.music": tap], outputUID: "speakers", failed: [])
               == [.remove(bundleID: "com.apple.music")], "an app that stops holding audio loses its tap")
        expect(AppVolumePlan.steps(apps: [app], settings: [], existing: ["com.apple.music": tap], outputUID: "speakers", failed: [])
               == [.remove(bundleID: "com.apple.music")], "a removed setting removes the tap")
        expect(AppVolumePlan.steps(apps: [app], settings: [music], existing: [:], outputUID: "speakers", failed: ["com.apple.music"]).isEmpty,
               "a refused app is not retried on every refresh")
        expect(AppVolumePlan.steps(apps: [app], settings: [music], existing: [:], outputUID: nil, failed: []).isEmpty,
               "no output device means no taps")

        // --- The render callback ---------------------------------------------
        failures += renderChecks()

        // --- Bridge ------------------------------------------------------------
        expect((try? BridgeRequest.decode(type: "volume.set", payload: ["bundleID": "com.apple.Music", "volume": 40, "muted": true]))
               == .volumeSet(bundleID: "com.apple.Music", volume: 40, muted: true), "volume.set decodes")
        for (payload, reason) in [
            (["bundleID": "com.apple.Music", "volume": 140, "muted": false] as [String: Any], "a volume above 100"),
            (["bundleID": "com.apple.Music", "volume": 40.5, "muted": false], "a fractional volume"),
            (["bundleID": "com.apple.Music", "volume": true, "muted": false], "a boolean volume"),
            (["bundleID": "com.apple.Music", "volume": 40, "muted": 1], "a numeric mute"),
            (["bundleID": "", "volume": 40, "muted": false], "an empty bundle id"),
        ] {
            expect((try? BridgeRequest.decode(type: "volume.set", payload: payload)) == nil, "volume.set rejects \(reason)")
        }

        // --- App Model and snapshot -------------------------------------------
        let suite = "ArfanMenu3Volume.\(UUID().uuidString)"
        if let defaults = UserDefaults(suiteName: suite) {
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("ArfanMenu3Volume-\(UUID().uuidString)")
            defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
            let settings = AppSettings(defaults: defaults)
            let model = AppModel(settings: settings, shortcutLibrary: ShortcutLibrary(fileURL: root.appendingPathComponent("library.json"), defaults: defaults))
            expect((try? model.setAppVolume(bundleID: "org.example.NotPlaying", volume: 30, muted: false)) == nil,
                   "an app that holds no audio cannot be added")
            settings.appVolumes = [music]
            do { try model.setAppVolume(bundleID: "COM.APPLE.MUSIC", volume: 20, muted: true) } catch { failures.append("a saved app can change: \(error)") }
            expect(settings.appVolumes == [AppVolumeSetting(bundleID: "com.apple.Music", name: "Music", volume: 20, muted: true)],
                   "a saved app keeps its name and changes in place")
            expect(AppSettings(defaults: defaults).appVolumes == settings.appVolumes, "app volumes persist")
            let snapshot = StateSnapshot(model: model)
            expect(snapshot.volume.adjusted == [.init(bundleID: "com.apple.Music", name: "Music", volume: 20, muted: true, running: false, playing: false)],
                   "the snapshot lists a saved app that is not running")
            expect(snapshot.volume.supported == AppVolumeEngine.isSupported, "the snapshot says whether this macOS can tap apps")
            model.removeAppVolume(bundleID: "com.apple.music")
            expect(settings.appVolumes.isEmpty, "removing an app forgets it")
            defaults.set(Data("[{\"bundleID\":\"\",\"name\":\"x\",\"volume\":5,\"muted\":false}]".utf8), forKey: AppVolumeSetting.defaultsKey)
            expect(AppSettings(defaults: defaults).appVolumes.isEmpty, "an invalid saved list is not loaded")
        } else { failures.append("app volume defaults suite") }

        return failures
    }

    /// Builds buffer lists by hand and checks gain, channel mapping and silence.
    private static func renderChecks() -> [String] {
        var failures: [String] = []
        func expect(_ value: @autoclosure () -> Bool, _ message: String) { if !value() { failures.append(message) } }
        guard #available(macOS 14.2, *) else { return failures }

        func list(_ buffers: [(channels: UInt32, samples: [Float])]) -> (UnsafeMutablePointer<AudioBufferList>, [UnsafeMutablePointer<Float>]) {
            let pointer = AudioBufferList.allocate(maximumBuffers: max(buffers.count, 1))
            pointer.count = buffers.count
            var storage: [UnsafeMutablePointer<Float>] = []
            for (index, buffer) in buffers.enumerated() {
                let data = UnsafeMutablePointer<Float>.allocate(capacity: max(buffer.samples.count, 1))
                data.initialize(from: buffer.samples, count: buffer.samples.count)
                storage.append(data)
                pointer[index] = AudioBuffer(mNumberChannels: buffer.channels, mDataByteSize: UInt32(buffer.samples.count * 4), mData: data)
            }
            return (pointer.unsafeMutablePointer, storage)
        }
        /// `AudioBufferList.allocate` uses calloc, so the list goes back through free.
        func release(_ value: (UnsafeMutablePointer<AudioBufferList>, [UnsafeMutablePointer<Float>])) {
            value.1.forEach { $0.deallocate() }
            Darwin.free(value.0)
        }

        // An interleaved stereo tap after a device input stream, into a stereo output.
        let input = list([(1, [9, 9]), (2, [1, -1, 0.5, -0.5])])
        let output = list([(2, [7, 7, 7, 7])])
        AppVolumeTap.render(input: UnsafePointer(input.0), output: output.0, gain: 0.5, tapChannels: 2, interleaved: true)
        expect(Array(UnsafeBufferPointer(start: output.1[0], count: 4)) == [0.5, -0.5, 0.25, -0.25],
               "the tap's samples reach the output at the gain, skipping the device's own input")
        release(input); release(output)

        // A non-interleaved stereo tap into four separate output channels wraps L, R, L, R.
        let split = list([(1, [1, 2]), (1, [3, 4])])
        let surround = list([(1, [0, 0]), (1, [0, 0]), (1, [0, 0]), (1, [0, 0])])
        AppVolumeTap.render(input: UnsafePointer(split.0), output: surround.0, gain: 1, tapChannels: 2, interleaved: false)
        expect(surround.1.map { Array(UnsafeBufferPointer(start: $0, count: 2)) } == [[1, 2], [3, 4], [1, 2], [3, 4]],
               "each output channel takes the tap channel at its position")
        release(split); release(surround)

        // No tap buffer at all leaves silence, not whatever was in the output.
        let empty = list([])
        let stale = list([(2, [5, 5, 5, 5])])
        AppVolumeTap.render(input: UnsafePointer(empty.0), output: stale.0, gain: 1, tapChannels: 2, interleaved: true)
        expect(Array(UnsafeBufferPointer(start: stale.1[0], count: 4)) == [0, 0, 0, 0], "a missing tap buffer renders silence")
        release(empty); release(stale)
        return failures
    }
}
