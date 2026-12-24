import Foundation

/// A small in-memory log the Debug Page reads.
///
/// MiddleClick works until it suddenly does not, and the causes are invisible
/// from the outside: macOS disables a slow event tap, or the trackpad stops
/// streaming contact frames after sleep or a reconnect. Both are recorded here,
/// with every conversion decision, so a session that stopped working can say
/// what it saw. Nothing is written to disk and the buffer is bounded.
final class DebugLog {
    static let shared = DebugLog()

    struct Entry: Codable, Equatable {
        var uptime: TimeInterval
        var time: String
        var category: String
        var message: String
    }

    private let limit = 400
    private let lock = NSLock()
    private var entries: [Entry] = []
    private var formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss.SSS"
        return formatter
    }()

    /// Called from the multitouch thread and inside event-tap callbacks, so it
    /// does no formatting beyond the timestamp and never touches the main queue.
    func log(_ category: String, _ message: String) {
        let entry = Entry(uptime: ProcessInfo.processInfo.systemUptime,
                          time: lock.withLock { formatter.string(from: Date()) },
                          category: category, message: message)
        lock.withLock {
            entries.append(entry)
            if entries.count > limit { entries.removeFirst(entries.count - limit) }
        }
    }

    /// Newest first, which is the order the page shows.
    func recent() -> [Entry] { lock.withLock { entries.reversed() } }

    func clear() { lock.withLock { entries.removeAll() } }

    var plainText: String {
        recent().reversed().map { "\($0.time)  \($0.category)  \($0.message)" }.joined(separator: "\n")
    }
}

/// Two decimals, without the cost and locale of a formatter on a hot path.
func debugSeconds(_ value: TimeInterval) -> String {
    String(format: "%.3f", value)
}
