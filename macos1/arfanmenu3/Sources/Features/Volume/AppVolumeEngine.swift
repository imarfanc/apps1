import AppKit
import CoreAudio
import Darwin

/// Per-app volume: which running apps hold audio, and a tap for each one the
/// person turned down or muted.
///
/// Core Audio says when the set of audio processes, a process's playing state,
/// or the default output device changes; each of those refreshes the list and
/// brings the taps in line with `AppVolumePlan`. Taps are built and destroyed
/// on a serial queue, because those calls can block while a device
/// reconfigures, and the main thread must never wait on them.
@MainActor
final class AppVolumeEngine: @preconcurrency FeatureEngine {
    private(set) var isRunning = false
    private(set) var diagnostic: String?
    /// macOS refused a tap, which is what a missing System Audio Recording
    /// permission looks like. The page offers the Privacy pane.
    private(set) var needsPermission = false
    /// Running apps with an audio connection, playing ones first.
    private(set) var apps: [AudioApp] = []
    var changed: (() -> Void)?

    static var isSupported: Bool { if #available(macOS 14.2, *) { true } else { false } }
    static let unsupportedMessage = "Per-app volume needs macOS 14.2 or later."

    private var settings: [AppVolumeSetting] = []
    /// Live taps by lowercased bundle identifier, as the plan sees them.
    private var taps: [String: AppVolumePlan.Tap] = [:]
    /// The tap objects themselves, touched only on `halQueue`.
    nonisolated(unsafe) private var built: [String: AnyObject] = [:]
    private var failed: Set<String> = []
    private var outputUID: String?
    private let halQueue = DispatchQueue(label: "io.github.imarfanc.arfanmenu3.volume", qos: .userInitiated)
    private var systemListeners: [(AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []
    private var processListeners: [AudioObjectID: AudioObjectPropertyListenerBlock] = [:]
    private var wakeObserver: NSObjectProtocol?
    private var refreshScheduled = false

    func configure(_ settings: [AppVolumeSetting]) {
        guard settings != self.settings else { return }
        // A changed choice is a reason to try a refused app again.
        let changedApps = Set(settings.map { $0.bundleID.lowercased() }).symmetricDifference(self.settings.map { $0.bundleID.lowercased() })
            .union(settings.filter { setting in self.settings.first { $0.bundleID.lowercased() == setting.bundleID.lowercased() } != setting }
                .map { $0.bundleID.lowercased() })
        failed.subtract(changedApps)
        if failed.isEmpty { needsPermission = false }
        self.settings = settings
        if isRunning { reconcile() }
    }

    func start() {
        guard !isRunning else { return }
        guard Self.isSupported else { diagnostic = Self.unsupportedMessage; return }
        isRunning = true
        diagnostic = nil
        for selector in [kAudioHardwarePropertyProcessObjectList, kAudioHardwarePropertyDefaultOutputDevice] {
            var address = Self.address(selector)
            let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                // Delivered on the main queue, as requested below.
                MainActor.assumeIsolated { self?.scheduleRefresh() }
            }
            if AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, block) == noErr {
                systemListeners.append((address, block))
            }
        }
        // A sleeping Mac can leave an aggregate device stale; build taps again.
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.rebuildAll() }
        }
        refresh()
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        for (address, block) in systemListeners {
            var address = address
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, block)
        }
        systemListeners.removeAll()
        syncProcessListeners([])
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
        wakeObserver = nil
        apply(taps.keys.sorted().map { .remove(bundleID: $0) })
        apps = []
        changed?()
    }

    private func scheduleRefresh() {
        guard isRunning, !refreshScheduled else { return }
        refreshScheduled = true
        // Coalesce a burst: an app starting playback changes several properties at once.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            guard let self else { return }
            self.refreshScheduled = false
            self.refresh()
        }
    }

    /// Reads the audio processes and the output device, then reconciles.
    func refresh() {
        guard isRunning else { return }
        let objects = Self.processObjects()
        syncProcessListeners(objects)
        let next = Self.audioApps(from: objects)
        outputUID = Self.defaultOutputUID()
        let different = next != apps
        apps = next
        reconcile()
        if different { changed?() }
    }

    private func rebuildAll() {
        guard isRunning else { return }
        apply(taps.keys.sorted().map { .remove(bundleID: $0) })
        failed.removeAll()
        refresh()
    }

    private func reconcile() {
        let steps = AppVolumePlan.steps(apps: apps, settings: settings, existing: taps, outputUID: outputUID, failed: failed)
        apply(steps)
    }

    /// The plan's bookkeeping happens here at once; the HAL work follows on
    /// the queue, in order, so a remove always lands before its replacement.
    private func apply(_ steps: [AppVolumePlan.Step]) {
        guard #available(macOS 14.2, *) else { return }
        for step in steps {
            switch step {
            case .remove(let key):
                taps[key] = nil
                halQueue.async { [weak self] in
                    (self?.built.removeValue(forKey: key) as? AppVolumeTap)?.destroy()
                }
            case .setGain(let key, let gain):
                halQueue.async { [weak self] in (self?.built[key] as? AppVolumeTap)?.gain = gain }
            case .create(let plan, let gain):
                taps[plan.bundleID] = plan
                halQueue.async { [weak self] in
                    do {
                        let tap = try AppVolumeTap(plan: plan, gain: gain)
                        self?.built[plan.bundleID] = tap
                    } catch {
                        let refused: Bool = { if case AppVolumeTap.Failure.tapRefused = error { true } else { false } }()
                        DispatchQueue.main.async { [weak self] in self?.tapFailed(plan, refused: refused, error: error) }
                    }
                }
            }
        }
    }

    private func tapFailed(_ plan: AppVolumePlan.Tap, refused: Bool, error: Error) {
        guard taps[plan.bundleID] == plan else { return }
        taps[plan.bundleID] = nil
        failed.insert(plan.bundleID)
        if refused { needsPermission = true }
        DebugLog.shared.log("volume", "Could not change the volume of \(plan.bundleID): \(error)")
        changed?()
    }

    // MARK: Listening to processes

    /// A process starting or stopping playback flips only its own property, so
    /// each process gets a listener while it exists.
    private func syncProcessListeners(_ objects: [AudioObjectID]) {
        let live = Set(objects)
        for (object, block) in processListeners where !live.contains(object) {
            var address = Self.address(kAudioProcessPropertyIsRunningOutput)
            AudioObjectRemovePropertyListenerBlock(object, &address, .main, block)
            processListeners[object] = nil
        }
        for object in objects where processListeners[object] == nil {
            var address = Self.address(kAudioProcessPropertyIsRunningOutput)
            let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                MainActor.assumeIsolated { self?.scheduleRefresh() }
            }
            if AudioObjectAddPropertyListenerBlock(object, &address, .main, block) == noErr { processListeners[object] = block }
        }
    }

    // MARK: Reading Core Audio

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }

    /// Every scalar read here (a pid, a flag, an object id) is 32 bits wide.
    private static func read32(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> UInt32? {
        var address = address(selector)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr ? value : nil
    }

    static func processObjects() -> [AudioObjectID] {
        var address = address(kAudioHardwarePropertyProcessObjectList)
        let system = AudioObjectID(kAudioObjectSystemObject)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var objects = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &objects) == noErr else { return [] }
        return Array(objects.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
    }

    /// Groups audio processes under the regular app that owns them.
    static func audioApps(from objects: [AudioObjectID]) -> [AudioApp] {
        let own = ProcessInfo.processInfo.processIdentifier
        var byOwner: [pid_t: AudioApp] = [:]
        for object in objects {
            guard let raw = read32(object, kAudioProcessPropertyPID), case let pid = pid_t(bitPattern: raw), pid > 0, pid != own,
                  let app = AudioAppOwner.regularApp(for: pid), app.processIdentifier != own,
                  let bundleID = app.bundleIdentifier, !bundleID.isEmpty else { continue }
            let playing = (read32(object, kAudioProcessPropertyIsRunningOutput) ?? 0) != 0
            var entry = byOwner[app.processIdentifier]
                ?? AudioApp(bundleID: bundleID, name: app.localizedName ?? bundleID, pid: app.processIdentifier, processObjects: [], playing: false)
            entry.processObjects.append(object)
            entry.playing = entry.playing || playing
            byOwner[app.processIdentifier] = entry
        }
        return byOwner.values.map { app in
            var app = app
            app.processObjects.sort()
            return app
        }.sorted {
            if $0.playing != $1.playing { return $0.playing }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    static func defaultOutputUID() -> String? {
        guard let device = read32(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice),
              device != 0 else { return nil }
        var address = address(kAudioDevicePropertyDeviceUID)
        var uid: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &uid) == noErr, let uid else { return nil }
        return uid.takeRetainedValue() as String
    }
}

/// The regular app a process belongs to. Browsers and WebKit play audio from
/// helper processes; macOS's own responsibility record names the app, and the
/// parent chain is the fallback.
enum AudioAppOwner {
    private typealias Responsible = @convention(c) (pid_t) -> pid_t
    /// Exported by libsystem and resolved at run time, so a missing symbol only
    /// costs the helper-process grouping.
    private static let responsible: Responsible? = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid")
        .map { unsafeBitCast($0, to: Responsible.self) }

    static func regularApp(for pid: pid_t) -> NSRunningApplication? {
        var candidates = [pid]
        if let responsible, case let owner = responsible(pid), owner > 0, owner != pid { candidates.insert(owner, at: 0) }
        for start in candidates {
            var current = start
            for _ in 0..<8 {
                if let app = NSRunningApplication(processIdentifier: current), app.activationPolicy == .regular { return app }
                guard let next = parent(of: current), next > 1, next != current else { break }
                current = next
            }
        }
        return nil
    }

    static func parent(of pid: pid_t) -> pid_t? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.size
        var name: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&name, 4, &info, &size, nil, 0) == 0, size > 0 else { return nil }
        return info.kp_eproc.e_ppid
    }
}
