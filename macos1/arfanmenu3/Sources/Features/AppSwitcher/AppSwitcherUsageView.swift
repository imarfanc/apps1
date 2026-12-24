import AppKit

/// Fixed-width metric rows keep the hover panel from jumping as values change.
@MainActor
final class SwitcherUsageView: NSView {
    private let title = NSTextField(labelWithString: "")
    private var fields: [NSTextField] = []
    private(set) var preferredSize = CGSize(width: 100, height: 28)

    static func bytes(_ value: Double?) -> String {
        guard let value, value.isFinite, value >= 0 else { return "Unavailable" }
        let units = ["B", "KB", "MB", "GB", "TB"]
        var amount = value, unit = 0
        while amount >= 1024 && unit < units.count - 1 { amount /= 1024; unit += 1 }
        return String(format: amount >= 100 || unit == 0 ? "%.0f %@" : "%.1f %@", amount, units[unit])
    }
    static func rows(configuration c: AppSwitcherConfiguration, snapshot s: SwitcherUsageSnapshot) -> [(String, String)] {
        func rate(_ value: Double?, ready: Bool) -> String { ready ? (value.map { bytes($0) + "/s" } ?? "Unavailable") : "Measuring…" }
        var rows: [(String, String)] = []
        if c.hoverRAM { rows.append(("RAM", s.sampled ? bytes(s.memory) : "Measuring…")) }
        if c.hoverCPU { rows.append(("CPU", s.ratesReady ? (s.cpu.map { String(format: "%.1f%%", $0) } ?? "Unavailable") : "Measuring…")) }
        if c.hoverDisk {
            rows.append(("Disk read", rate(s.diskRead, ready: s.ratesReady)))
            rows.append(("Disk write", rate(s.diskWritten, ready: s.ratesReady)))
        }
        if c.hoverNetwork {
            rows.append(("Network received", rate(s.received, ready: s.networkReady)))
            rows.append(("Network sent", rate(s.sent, ready: s.networkReady)))
        }
        return rows
    }
    override init(frame: NSRect) {
        super.init(frame: frame)
        title.font = .systemFont(ofSize: 13); title.textColor = .labelColor; title.lineBreakMode = .byTruncatingTail
        addSubview(title)
    }
    required init?(coder: NSCoder) { fatalError("not used") }
    override var isFlipped: Bool { true }
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        title.frame.size.width = max(0, newSize.width - 28)
    }

    func update(name: String, configuration: AppSwitcherConfiguration, snapshot: SwitcherUsageSnapshot, running: Bool) {
        fields.forEach { $0.removeFromSuperview() }; fields = []
        title.stringValue = name; title.sizeToFit()
        guard configuration.hasHoverUsage else {
            setAccessibilityLabel(name)
            preferredSize = CGSize(width: title.frame.width + 28, height: 28)
            title.frame = CGRect(x: 14, y: (28 - title.frame.height) / 2, width: title.frame.width, height: title.frame.height)
            return
        }
        let rows = running ? Self.rows(configuration: configuration, snapshot: snapshot) : []
        preferredSize = CGSize(width: 280, height: 58 + rows.count * 21)
        title.frame = CGRect(x: 14, y: 10, width: 252, height: 18)
        for (index, row) in rows.enumerated() {
            let label = NSTextField(labelWithString: row.0), value = NSTextField(labelWithString: row.1)
            label.font = .systemFont(ofSize: 12); label.textColor = .secondaryLabelColor
            value.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular); value.textColor = .labelColor; value.alignment = .right
            label.frame = CGRect(x: 14, y: 34 + index * 21, width: 120, height: 18)
            value.frame = CGRect(x: 136, y: 34 + index * 21, width: 130, height: 18)
            for field in [label, value] { addSubview(field); fields.append(field) }
        }
        let footer = NSTextField(labelWithString: !running ? "Not running" : snapshot.partial ? "Some process counters are unavailable" : "App + child processes")
        footer.font = .systemFont(ofSize: 10); footer.textColor = .secondaryLabelColor
        footer.frame = CGRect(x: 14, y: preferredSize.height - 21, width: 252, height: 15)
        addSubview(footer); fields.append(footer)
        setAccessibilityLabel(([name] + rows.map { "\($0.0): \($0.1)" } + [footer.stringValue]).joined(separator: ", "))
    }
}
