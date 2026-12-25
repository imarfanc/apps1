import Foundation
import Darwin

/// Today as year.month.day for the names exports suggest, such as ArfanKeys1-data-26.10.29.json.
func exportDay(_ date: Date = Date()) -> String {
    let format = DateFormatter(); format.locale = Locale(identifier: "en_US_POSIX"); format.dateFormat = "yy.MM.dd"
    return format.string(from: date)
}

/// Publish a fully written, owner-only file in one rename. Failures leave the old destination intact.
enum PrivateDataFile {
    static func write(_ data: Data, to url: URL) throws {
        let temporary = url.deletingLastPathComponent().appendingPathComponent(".arfankeys-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: temporary) }
        guard FileManager.default.createFile(atPath: temporary.path, contents: data, attributes: [.posixPermissions: 0o600]) else {
            throw LayoutError("Could not write data in the chosen folder.")
        }
        guard rename(temporary.path, url.path) == 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
    }
}

/// Portable learning data and optional all-time usage. Never includes settings or credentials.
struct DataBackup: Codable {
    var format = "ArfanKeys1-data"
    var version = 1
    var exportedAt = Date()
    var learned: LearnedVocabulary.Snapshot
    var usageTotals: [String: PredictionUsage]?
    static let maximumBytes = 10 * 1024 * 1024

    init(vocabulary: LearnedVocabulary, settings: Settings, includeUsage: Bool) {
        learned = vocabulary.snapshot
        usageTotals = includeUsage ? Dictionary(uniqueKeysWithValues: settings.usageTotals.map { ($0.key.rawValue, $0.value) }) : nil
    }

    func encoded() throws -> Data {
        try validate()
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }

    func write(to url: URL) throws {
        try PrivateDataFile.write(encoded(), to: url)
    }

    static func read(from url: URL) throws -> DataBackup {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        return try decode(file.read(upToCount: maximumBytes + 1) ?? Data())
    }

    static func decode(_ data: Data) throws -> DataBackup {
        guard data.count <= maximumBytes else { throw LayoutError("The data file is too large (maximum 10 MB).") }
        let object = try JSONSerialization.jsonObject(with: data)
        guard let root = object as? [String: Any] else { throw LayoutError("Expected a JSON data backup.") }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let value = try decoder.singleValueContainer()
            if let number = try? value.decode(Double.self) { return Date(timeIntervalSinceReferenceDate: number) }
            let text = try value.decode(String.self)
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = formatter.date(from: text) { return date }
            formatter.formatOptions = [.withInternetDateTime]
            guard let date = formatter.date(from: text) else { throw LayoutError("An imported timestamp is invalid.") }
            return date
        }
        let backup: DataBackup
        if root["format"] != nil || root["learned"] != nil {
            backup = try decoder.decode(DataBackup.self, from: data)
        } else {
            // Accept the existing learned-words.json file and copied Raw JSON too.
            let snapshot = try decoder.decode(LearnedVocabulary.Snapshot.self, from: data)
            backup = DataBackup(learned: snapshot)
        }
        try backup.validate()
        return backup
    }

    private init(learned: LearnedVocabulary.Snapshot) { self.learned = learned }

    func validate() throws {
        guard format == "ArfanKeys1-data", version == 1, learned.version == 1 else {
            throw LayoutError("This data format/version is not supported.")
        }
        guard learned.words.count <= 5000, learned.sequences.count <= 12000 else {
            throw LayoutError("The backup exceeds the limit of 5,000 words or 12,000 sequences.")
        }
        for (key, entry) in learned.words {
            guard LearnedVocabulary.word(key) == key, LearnedVocabulary.word(entry.text) == key else {
                throw LayoutError("The backup contains an invalid word entry.")
            }
            try Self.validate(entry)
        }
        for (key, entry) in learned.sequences {
            let words = key.split(separator: " ").map(String.init)
            guard (2...3).contains(words.count), words.joined(separator: " ") == key,
                  words.allSatisfy({ LearnedVocabulary.word($0) == $0 }), entry.text == key else {
                throw LayoutError("The backup contains an invalid sequence entry.")
            }
            try Self.validate(entry)
        }
        for (provider, usage) in usageTotals ?? [:] {
            guard PredictionProvider(rawValue: provider) != nil else { throw LayoutError("The backup contains an unknown prediction provider.") }
            guard [usage.sent, usage.answered, usage.tokensIn, usage.tokensOut].allSatisfy({ (0...1_000_000_000_000).contains($0) }),
                  usage.answered <= usage.sent else { throw LayoutError("The backup contains invalid usage totals.") }
        }
    }

    private static func validate(_ entry: LearnedVocabulary.Entry) throws {
        guard (1...1_000_000).contains(entry.count),
              (-62_135_596_800...253_402_300_799).contains(entry.lastUsed.timeIntervalSince1970) else {
            throw LayoutError("The backup contains an invalid count or timestamp.")
        }
    }

    /// Idempotent merging: higher counts/latest timestamps, never add a backup to itself.
    func apply(to vocabulary: LearnedVocabulary, settings: Settings, includeUsage: Bool) throws {
        try validate()
        // Persist learning successfully before changing either in-memory learning or usage.
        try vocabulary.merge(learned)
        if includeUsage, let usageTotals {
            var totals = settings.usageTotals
            for (name, imported) in usageTotals {
                guard let provider = PredictionProvider(rawValue: name) else { continue }
                let old = totals[provider] ?? PredictionUsage()
                totals[provider] = PredictionUsage(sent: max(old.sent, imported.sent), answered: max(old.answered, imported.answered),
                                                    tokensIn: max(old.tokensIn, imported.tokensIn), tokensOut: max(old.tokensOut, imported.tokensOut))
            }
            settings.usageTotals = totals
        }
    }
}
