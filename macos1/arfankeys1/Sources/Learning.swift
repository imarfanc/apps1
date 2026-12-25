import Foundation

/// A bounded, inspectable statistical vocabulary. No transcripts or keystroke log.
final class LearnedVocabulary {
    struct Entry: Codable {
        var text: String
        var count: Int
        var lastUsed: Date
    }
    struct Snapshot: Codable {
        var version = 1
        var words: [String: Entry] = [:]
        /// Two or three lower-case words separated by spaces.
        var sequences: [String: Entry] = [:]
    }
    static let standardURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        .appendingPathComponent("ArfanKeys1/learned-words.json")
    let url: URL?
    private(set) var snapshot = Snapshot()
    private(set) var problem: String?
    private var pendingSave: DispatchWorkItem?
    var onChange: (() -> Void)?
    var now: () -> Date = Date.init
    private(set) var revision = 0

    init(url: URL?) {
        self.url = url
        guard let url, FileManager.default.fileExists(atPath: url.path) else { return }
        do {
            let saved = try JSONDecoder().decode(Snapshot.self, from: Data(contentsOf: url))
            guard saved.version == 1 else { throw LayoutError("Unsupported learned-data version") }
            snapshot.words = saved.words.filter { Self.word($0.key) == $0.key && $0.value.count > 0 }
            snapshot.sequences = saved.sequences.filter {
                let words = $0.key.split(separator: " ").map(String.init)
                return (2...3).contains(words.count) && words.allSatisfy { Self.word($0) == $0 } && $0.value.count > 0
            }
            trim()
        } catch { problem = "Could not load learned words: \(error.localizedDescription)" }
    }

    /// Only ordinary words: exclude numbers, URLs, email addresses and long token-like strings.
    static func word(_ text: String) -> String? {
        let text = text.replacingOccurrences(of: "’", with: "'")
        guard (1...32).contains(text.count), text.first?.isLetter == true, text.last?.isLetter == true,
              text.allSatisfy({ $0.isLetter || $0 == "'" }),
              text.count > 1 || ["a", "i"].contains(text.lowercased()) else { return nil }
        return text.lowercased()
    }

    /// Context is used for ranking only, never imported into the personal store.
    static func contextWords(_ text: String) -> [String] {
        let sentence = text.components(separatedBy: CharacterSet(charactersIn: ".!?\n\r\t")).last ?? ""
        return sentence.split(whereSeparator: { $0.isWhitespace }).suffix(2).compactMap { word(String($0)) }
    }

    func record(_ text: String, after history: [String]) {
        guard let token = Self.word(text) else { return }
        func entry(_ text: String, previous: Entry?) -> Entry {
            Entry(text: text, count: min((previous?.count ?? 0) + 1, 1_000_000), lastUsed: now())
        }
        snapshot.words[token] = entry(text, previous: snapshot.words[token])
        let prior = history.suffix(2).compactMap(Self.word)
        for length in 1...2 where prior.count >= length {
            let phrase = (prior.suffix(length) + [token]).joined(separator: " ")
            snapshot.sequences[phrase] = entry(phrase, previous: snapshot.sequences[phrase])
        }
        trim()
        changed()
    }

    private func trim() { snapshot = Self.bounded(snapshot) }

    private static func bounded(_ snapshot: Snapshot) -> Snapshot {
        func bounded(_ entries: [String: Entry], limit: Int) -> [String: Entry] {
            guard entries.count > limit else { return entries }
            return Dictionary(uniqueKeysWithValues: entries.sorted {
                $0.value.lastUsed == $1.value.lastUsed ? $0.key < $1.key : $0.value.lastUsed > $1.value.lastUsed
            }.prefix(limit).map { ($0.key, $0.value) })
        }
        var result = snapshot
        result.words = bounded(snapshot.words, limit: 5000)
        result.sequences = bounded(snapshot.sequences, limit: 12000)
        return result
    }

    /// The importer validates before merging. A failed disk write leaves the current model intact.
    func merge(_ imported: Snapshot) throws {
        func merged(_ current: [String: Entry], _ added: [String: Entry]) -> [String: Entry] {
            current.merging(added) { old, new in
                Entry(text: new.lastUsed > old.lastUsed ? new.text : old.text,
                      count: max(old.count, new.count), lastUsed: max(old.lastUsed, new.lastUsed))
            }
        }
        var candidate = snapshot
        candidate.words = merged(candidate.words, imported.words)
        candidate.sequences = merged(candidate.sequences, imported.sequences)
        candidate = Self.bounded(candidate)
        if let url {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try PrivateDataFile.write(JSONEncoder().encode(candidate), to: url)
        }
        pendingSave?.cancel()
        pendingSave = nil
        snapshot = candidate
        problem = nil
        revision += 1
        onChange?()
    }

    /// Context matches dominate overall popularity; frequency and recency break ties.
    func candidates(context: String, prefix: String, limit: Int = 32, contextOnly: Bool = false) -> [String] {
        let prior = Self.contextWords(context), prefix = prefix.lowercased()
        var scores: [String: Double] = [:]
        var contextual = Set<String>()
        for (word, entry) in snapshot.words where word.hasPrefix(prefix) && word != prefix {
            let age = max(0, now().timeIntervalSince(entry.lastUsed)) / 86400
            scores[word] = log1p(Double(entry.count)) + 2 / (1 + age / 7)
        }
        for length in 1...2 where prior.count >= length {
            let start = prior.suffix(length).joined(separator: " ") + " "
            for (phrase, entry) in snapshot.sequences where phrase.hasPrefix(start) {
                let next = String(phrase.dropFirst(start.count))
                guard !next.contains(" "), next.hasPrefix(prefix), next != prefix else { continue }
                contextual.insert(next)
                scores[next, default: 0] += Double(length * 12) * log1p(Double(entry.count))
            }
        }
        return scores.filter { !contextOnly || contextual.contains($0.key) }.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }.prefix(limit).map {
            snapshot.words[$0.key]?.text ?? $0.key
        }
    }

    func remove(word: String) {
        guard let token = Self.word(word) else { return }
        snapshot.words[token] = nil
        snapshot.sequences = snapshot.sequences.filter { !$0.key.split(separator: " ").contains(Substring(token)) }
        changed()
    }

    func clear() {
        snapshot = Snapshot()
        changed()
        flush()
    }

    func rawJSON() -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return (try? encoder.encode(snapshot)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
    }

    private func changed() {
        revision += 1
        onChange?()
        guard url != nil else { return }
        pendingSave?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.flush() }
        pendingSave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: work)
    }

    func flush() {
        pendingSave?.cancel()
        pendingSave = nil
        guard let url else { return }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(snapshot).write(to: url, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            problem = nil
        } catch { problem = "Could not save learned words: \(error.localizedDescription)" }
    }
}

/// Learns only completed words actually typed or explicitly accepted, not AX reads.
/// App switches, cursor moves, shortcuts, and edits across word boundaries reset it.
final class LearningBuffer {
    private var pending = ""
    private var history: [String] = []
    private var rejected = false
    var commit: ((String, [String]) -> Void)?
    var allow: () -> Bool = { true }

    func reset() { pending = ""; history = []; rejected = false }
    func deleteBackward() {
        if pending.isEmpty { reset(); rejected = true } else { pending.removeLast() }
    }
    func accept(_ text: String) {
        pending = ""; rejected = false
        typed(text + " ")
    }
    func typed(_ text: String) {
        // Multi-word pasted/programmatic blocks are not a typing history.
        guard text.count <= 64 else { reset(); return }
        for character in text {
            if character.isWhitespace {
                let token = pending.trimmingCharacters(in: CharacterSet(charactersIn: ".,!?;:\"()[]"))
                let endsSentence = pending.last.map { ".!?".contains($0) } ?? false
                if !rejected, LearnedVocabulary.word(token) != nil, allow() {
                    commit?(token, history)
                    history = Array((history + [token]).suffix(2))
                } else if !pending.isEmpty || rejected { history = [] }
                pending = ""; rejected = false
                if character.isNewline || character == "\t" || endsSentence { history = [] }
            } else {
                pending.append(character)
                if pending.count > 64 { rejected = true; pending = String(pending.suffix(64)) }
            }
        }
    }
}

/// Seed sequences are bundled examples, kept distinct from personal data.
final class LocalCandidateBuilder {
    private let seed: LearnedVocabulary
    init(seedURL: URL? = Bundle.main.resourceURL?.appendingPathComponent("Words/phrases.txt")) {
        seed = LearnedVocabulary(url: nil)
        seed.now = { Date(timeIntervalSince1970: 0) }
        let buffer = LearningBuffer()
        buffer.commit = { [seed] in seed.record($0, after: $1) }
        for line in ((seedURL.flatMap { try? String(contentsOf: $0, encoding: .utf8) }) ?? "").split(separator: "\n") {
            buffer.reset()
            // Feed one word at a time, just like typing.
            for word in line.split(separator: " ") { buffer.typed(String(word) + " ") }
        }
    }

    func candidates(context: String, word: String, personal: LearnedVocabulary?, dictionary: WordList, spelling: [String], limit: Int = 64) -> [String] {
        let personalWords = personal?.candidates(context: context, prefix: word, limit: 24) ?? []
        let personalContext = personal?.candidates(context: context, prefix: word, limit: 24, contextOnly: true) ?? []
        let seedWords = seed.candidates(context: context, prefix: word, limit: 24, contextOnly: true)
        let general = word.isEmpty ? dictionary.frequent(limit: 64) : dictionary.candidates(for: word, limit: 48)
        var seen: Set<String> = [word.lowercased()]
        return (personalContext + seedWords + personalWords + spelling + general).compactMap { candidate in
            guard !candidate.isEmpty, seen.insert(candidate.lowercased()).inserted else { return nil }
            // Typed capitals win for completions; names retain their learned spelling.
            if !word.isEmpty, candidate.lowercased().hasPrefix(word.lowercased()) { return word + candidate.dropFirst(word.count) }
            return candidate
        }.prefix(limit).map { $0 }
    }
}
