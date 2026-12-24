import Foundation
import Darwin

struct SwitcherProcessUsage {
    var start: UInt64
    var cpu: UInt64
    var memory: UInt64
    var read: UInt64
    var written: UInt64
}

struct SwitcherUsageSample {
    var time: TimeInterval
    var processes: [Int32: SwitcherProcessUsage]
    var complete: Bool

    /// rusage CPU times are Mach ticks, not nanoseconds: 125/3 ns each on Apple silicon.
    private static let timebase: (numer: UInt64, denom: UInt64) = {
        var info = mach_timebase_info(); mach_timebase_info(&info)
        return (UInt64(info.numer), UInt64(info.denom))
    }()
    static func readUsage(_ pid: Int32) -> rusage_info_v2? {
        var info = rusage_info_v2()
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V2, $0) }
        }
        return result == 0 ? info : nil
    }
    static func collect(root: Int32) -> Self {
        var pending = [root], seen = Set<Int32>(), values: [Int32: SwitcherProcessUsage] = [:], complete = true
        while let pid = pending.popLast() {
            guard seen.insert(pid).inserted else { continue }
            guard seen.count <= 512 else { complete = false; break }
            // Exited children, including unreaped zombies still listed by their parent,
            // are skipped; only counters that cannot be read make the sample partial.
            guard let info = readUsage(pid) else { if errno != ESRCH { complete = false }; continue }
            if info.ri_proc_exit_abstime == 0 {
                values[pid] = SwitcherProcessUsage(start: info.ri_proc_start_abstime,
                    cpu: (info.ri_user_time + info.ri_system_time) * timebase.numer / timebase.denom,
                    memory: info.ri_phys_footprint, read: info.ri_diskio_bytesread, written: info.ri_diskio_byteswritten)
            }
            var children = [Int32](repeating: 0, count: 1024)
            let count = children.withUnsafeMutableBytes { proc_listchildpids(pid, $0.baseAddress, Int32($0.count)) }
            if count < 0 || count >= children.count { complete = false }
            pending.append(contentsOf: children.prefix(max(0, min(Int(count), children.count))).filter { $0 > 0 })
        }
        return Self(time: ProcessInfo.processInfo.systemUptime, processes: values, complete: complete)
    }
}

struct SwitcherUsageSnapshot {
    var memory: Double?
    var cpu: Double?
    var diskRead: Double?
    var diskWritten: Double?
    var received: Double?
    var sent: Double?
    var sampled = false
    var ratesReady = false
    var networkReady = false
    var partial = false

    mutating func apply(_ current: SwitcherUsageSample, previous: SwitcherUsageSample?) {
        sampled = true; partial = !current.complete
        memory = current.complete ? current.processes.values.reduce(0) { $0 + Double($1.memory) } : nil
        cpu = nil; diskRead = nil; diskWritten = nil
        ratesReady = previous != nil
        guard let previous, current.complete, previous.complete, current.time > previous.time else { return }
        var cpuDelta = 0.0, readDelta = 0.0, writeDelta = 0.0
        for (pid, value) in current.processes {
            guard let old = previous.processes[pid], old.start == value.start else { continue }
            cpuDelta += Double(value.cpu >= old.cpu ? value.cpu - old.cpu : 0)
            readDelta += Double(value.read >= old.read ? value.read - old.read : 0)
            writeDelta += Double(value.written >= old.written ? value.written - old.written : 0)
        }
        let seconds = current.time - previous.time
        cpu = cpuDelta / 1_000_000_000 / seconds * 100
        diskRead = readDelta / seconds; diskWritten = writeDelta / seconds
    }

    /// nettop -L repeats its header per sample. Discard the baseline and the
    /// first (potentially short) interval; the third sample spans one full second.
    static func networkRates(_ text: String, pids: Set<Int32>) -> (Double, Double)? {
        var sample = 0, received = 0.0, sent = 0.0
        for line in text.split(whereSeparator: \.isNewline) {
            let cells = line.split(separator: ",", omittingEmptySubsequences: false)
            if cells.count >= 3, cells[0].isEmpty, cells[1] == "bytes_in", cells[2] == "bytes_out" {
                sample += 1; received = 0; sent = 0; continue
            }
            guard sample == 3, cells.count >= 3 else { continue }
            // nettop lists every process once it ignores its -p filters, so keep only this app's tree.
            guard let suffix = cells[0].split(separator: ".").last, let pid = Int32(suffix), pids.contains(pid) else { continue }
            guard let incoming = Double(cells[1]), let outgoing = Double(cells[2]),
                  incoming.isFinite, outgoing.isFinite, incoming >= 0, outgoing >= 0 else { return nil }
            received += incoming; sent += outgoing
        }
        return sample == 3 ? (received, sent) : nil
    }
}

/// One hovered app only. Process reads happen off the main thread; nettop runs
/// only when its option is enabled, with bounded samples and a cancellation path.
@MainActor
final class AppSwitcherUsageMonitor {
    private let queue = DispatchQueue(label: "arfanmenu3.switcher-usage", qos: .utility)
    private var timer: Timer?
    private var generation = UUID()
    private var pid: Int32?
    private var rootStart: UInt64?
    private var wantsNetwork = false
    private var previous: SwitcherUsageSample?
    private(set) var snapshot = SwitcherUsageSnapshot()
    private var sampling = false
    private var networkProcess: Process?
    private var update: ((SwitcherUsageSnapshot) -> Void)?
    #if SELFTEST
    var networkPIDForTesting: Int32? { networkProcess?.processIdentifier }
    #endif

    /// Restarting for the same app keeps its readings; the caller renders `snapshot` itself.
    func start(pid: Int32, network: Bool, update: @escaping (SwitcherUsageSnapshot) -> Void) {
        self.update = update
        guard self.pid != pid || wantsNetwork != network || timer == nil else { return }
        stop(); self.pid = pid; wantsNetwork = network; self.update = update
        timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer!, forMode: .common)
        tick()
    }
    func stop() {
        generation = UUID(); timer?.invalidate(); timer = nil
        if let networkProcess, networkProcess.isRunning { networkProcess.terminate() }
        networkProcess = nil; update = nil; pid = nil; rootStart = nil
        previous = nil; snapshot = SwitcherUsageSnapshot(); sampling = false
    }
    private func tick() {
        guard let pid, !sampling else { return }
        sampling = true
        let expected = generation
        queue.async { [weak self] in
            let sample = SwitcherUsageSample.collect(root: pid)
            DispatchQueue.main.async {
                guard let self, self.generation == expected else { return }
                self.sampling = false
                guard let root = sample.processes[pid], self.rootStart == nil || self.rootStart == root.start else {
                    let notify = self.update
                    self.stop()
                    self.snapshot = SwitcherUsageSnapshot(sampled: true, ratesReady: true, networkReady: true, partial: true)
                    notify?(self.snapshot); return
                }
                self.rootStart = root.start
                self.snapshot.apply(sample, previous: self.previous); self.previous = sample
                self.update?(self.snapshot)
                // Rendering can close the label, which stops this monitor.
                if self.wantsNetwork, self.generation == expected { self.sampleNetwork(pids: Set(sample.processes.keys), expected: expected) }
            }
        }
    }
    private func sampleNetwork(pids: Set<Int32>, expected: UUID) {
        guard networkProcess == nil, !pids.isEmpty else { return }
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/nettop")
        process.arguments = ["-P", "-L", "3", "-d", "-s", "1", "-x", "-n", "-J", "bytes_in,bytes_out"]
            // Beyond 20 -p filters nettop silently ignores them all; the parser filters instead.
            + (pids.count <= 20 ? pids.sorted().flatMap { ["-p", String($0)] } : [])
        process.standardOutput = pipe; process.standardError = FileHandle.nullDevice
        networkProcess = process
        do { try process.run() } catch {
            networkProcess = nil; snapshot.networkReady = true; snapshot.received = nil; snapshot.sent = nil; update?(snapshot); return
        }
        // Closing a tooltip terminates nettop; a timeout also bounds a stalled tool.
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
            if process.isRunning { process.terminate() }
        }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            let rates = process.terminationStatus == 0
                ? SwitcherUsageSnapshot.networkRates(String(decoding: data, as: UTF8.self), pids: pids) : nil
            DispatchQueue.main.async {
                guard let self, self.generation == expected else { return }
                self.networkProcess = nil; self.snapshot.networkReady = true
                self.snapshot.received = rates?.0; self.snapshot.sent = rates?.1
                self.update?(self.snapshot)
                if rates != nil, self.generation == expected, let latest = self.previous {
                    self.sampleNetwork(pids: Set(latest.processes.keys), expected: expected)
                }
            }
        }
    }
}
