#if SELFTEST
import AppKit
import Darwin

@MainActor
enum AppSwitcherUsageSelfTest {
    static func run() -> [String] {
        _ = NSApplication.shared
        var failures: [String] = []
        func expect(_ ok: @autoclosure () -> Bool, _ message: String) { if !ok() { failures.append("Hover usage: " + message) } }
        func wait(_ predicate: () -> Bool) {
            let deadline = Date().addingTimeInterval(7)
            while !predicate() && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.02)) }
        }
        let old = SwitcherUsageSample(time: 10, processes: [10: .init(start: 1, cpu: 1_000_000_000, memory: 100, read: 1000, written: 500)], complete: true)
        let new = SwitcherUsageSample(time: 12, processes: [10: .init(start: 1, cpu: 6_000_000_000, memory: 300, read: 5000, written: 1500),
            11: .init(start: 2, cpu: 99_000_000_000, memory: 200, read: 9999, written: 9999)], complete: true)
        var snapshot = SwitcherUsageSnapshot()
        snapshot.apply(new, previous: old)
        expect(snapshot.cpu == 250 && snapshot.memory == 500 && snapshot.diskRead == 2000 && snapshot.diskWritten == 500,
               "rates use elapsed time, include memory of children, and avoid a spike for new children")
        var reused = new; reused.processes[10]?.start = 20
        snapshot.apply(reused, previous: old)
        expect(snapshot.cpu == 0 && snapshot.diskRead == 0, "PID reuse does not reuse old counters")
        var denied = new; denied.complete = false
        snapshot.apply(denied, previous: old)
        expect(snapshot.memory == nil && snapshot.cpu == nil && snapshot.partial, "denied counters are unavailable, not zero")
        snapshot.apply(old, previous: nil)
        expect(!snapshot.ratesReady && snapshot.memory == 100, "first sample shows memory while rates warm up")

        let header = ",bytes_in,bytes_out,\n"
        let csv = header + "App.10,90000,80000,\n" + header + "App.10,999,888,\n" + header + "App.10,2048,1024,\nHelper.11,512,256,\n"
        let rates = SwitcherUsageSnapshot.networkRates(csv, pids: [10, 11])
        expect(rates?.0 == 2560 && rates?.1 == 1280, "network uses the full interval and aggregates selected processes")
        expect(SwitcherUsageSnapshot.networkRates(header + header + header, pids: [10])?.0 == 0, "valid idle samples show zero")
        let unfiltered = header + header + header + "launchd.1,500,500,\nCodex (Service).10,100,50,\nmDNSResponder.240,7,7,\n"
        expect(SwitcherUsageSnapshot.networkRates(unfiltered, pids: [10]).map { [$0.0, $0.1] } == [100, 50],
               "rows for other processes are skipped when nettop ignores its PID filters")
        expect(SwitcherUsageSnapshot.networkRates("NStatManagerCreate failed", pids: [10]) == nil, "network failures stay unavailable")
        expect(SwitcherUsageSnapshot.networkRates(header + header + header + "App.10,NaN,0,\n", pids: [10]) == nil, "invalid network counters are rejected")

        let live = SwitcherUsageSample.collect(root: getpid())
        expect(live.processes[getpid()]?.memory ?? 0 > 0, "reads the real test process memory footprint")
        var spin = 0.0; let spinStart = Date()
        while Date().timeIntervalSince(spinStart) < 0.3 { spin += sin(spin) }
        var busy = SwitcherUsageSnapshot(); busy.apply(SwitcherUsageSample.collect(root: getpid()), previous: live)
        expect((busy.cpu ?? 0) > 50 && spin.isFinite, "a busy thread reads near one core, so Mach CPU ticks are converted to nanoseconds")
        var zombie: pid_t = 0
        let trueArgs: [UnsafeMutablePointer<CChar>?] = [strdup("/usr/bin/true"), nil]
        if posix_spawn(&zombie, "/usr/bin/true", nil, nil, trueArgs, nil) == 0 {
            usleep(200_000)
            let withZombie = SwitcherUsageSample.collect(root: getpid())
            expect(withZombie.complete && withZombie.processes[zombie] == nil, "an exited, unreaped child is skipped without making the sample partial")
            var status: Int32 = 0; waitpid(zombie, &status, 0)
        }
        trueArgs.forEach { free($0) }
        let monitor = AppSwitcherUsageMonitor()
        var updates = 0, measured: SwitcherUsageSnapshot?
        monitor.start(pid: getpid(), network: true) { value in updates += 1; measured = value }
        wait { measured?.networkReady == true }
        expect(measured?.sampled == true && measured?.networkReady == true, "live native and network samplers complete")
        let networkPID = monitor.networkPIDForTesting
        monitor.stop(); let stoppedUpdates = updates
        if let networkPID { wait { kill(networkPID, 0) != 0 } }
        RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        expect(updates == stoppedUpdates, "closing the tooltip ignores late results")
        if let networkPID { expect(kill(networkPID, 0) != 0, "closing the tooltip stops nettop") }

        var config = AppSwitcherConfiguration()
        for key in ["hoverRAM", "hoverCPU", "hoverDisk", "hoverNetwork"] {
            config = AppSwitcherSettingsMenu.applying(key, to: config)!
        }
        expect(config.hoverRAM && config.hoverCPU && config.hoverDisk && config.hoverNetwork, "native menu toggles every metric")
        let menu = AppSwitcherSettingsMenu().make(configuration: config, hasImage: false)
        expect(menu.items.first { $0.title == "Hover usage" }?.submenu?.items.allSatisfy { $0.state == .on } == true, "native menu reflects saved selections")
        let values = SwitcherUsageSnapshot(memory: 230_686_720, cpu: 132.5, diskRead: 2_097_152, diskWritten: 0,
            received: 122_880, sent: 9216, sampled: true, ratesReady: true, networkReady: true)
        let view = SwitcherUsageView(frame: .zero)
        view.update(name: "LibreWolf", configuration: config, snapshot: values, running: true)
        expect(view.preferredSize.width == 280 && view.preferredSize.height == 184, "all metrics fit a stable compact panel")
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        for (name, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            view.appearance = NSAppearance(named: appearance); view.frame = CGRect(origin: .zero, size: view.preferredSize)
            view.wantsLayer = true
            view.effectiveAppearance.performAsCurrentDrawingAppearance { view.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor }
            expect(view.subviews.allSatisfy { view.bounds.contains($0.frame) }, "\(name) metric fields stay inside the panel")
            if let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                view.cacheDisplay(in: view.bounds, to: bitmap)
                if let png = bitmap.representation(using: .png, properties: [:]) {
                    try? png.write(to: root.appendingPathComponent("build/switcher-usage-\(name)-test.png"))
                }
            }
        }
        view.update(name: "Closed app", configuration: config, snapshot: values, running: false)
        expect(view.preferredSize.height == 58, "closed pins show Not running without fake readings")
        view.update(name: "LibreWolf", configuration: AppSwitcherConfiguration(), snapshot: values, running: true)
        expect(view.preferredSize.height == 28 && view.subviews.count == 1, "disabled metrics preserve the name-only tooltip")
        view.update(name: String(repeating: "Long app name ", count: 40), configuration: AppSwitcherConfiguration(), snapshot: values, running: true)
        view.setFrameSize(NSSize(width: 280, height: 28))
        expect(view.subviews.allSatisfy { view.bounds.contains($0.frame) }, "long names truncate within the screen-clamped label")
        print("Hover usage checks: real process counters, sampled network, rates, PID reuse, unavailable data, cancellation, settings and light/dark layout")
        return failures
    }
}
#endif
