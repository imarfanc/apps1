import AppKit

/// The app's own words, for a ranking provider to choose from when the macOS
/// spelling service is switched off. `Resources/Words/english.txt` holds the
/// common ones, most common first; the system dictionary fills in the rest.
final class WordList {
    static let shared = WordList(common: Bundle.main.resourceURL?.appendingPathComponent("Words/english.txt"),
                                 dictionary: URL(fileURLWithPath: "/usr/share/dict/words"))

    private let common: [String]
    private let dictionaryFile: URL?
    /// Every dictionary word in lower case, sorted, read the first time a common word is not enough.
    private lazy var dictionary: [String] = {
        guard let dictionaryFile, let text = try? String(contentsOf: dictionaryFile, encoding: .utf8) else { return [] }
        return Array(Set(text.split(separator: "\n").map { $0.lowercased() })).sorted()
    }()

    init(common: URL?, dictionary: URL?) {
        let text = common.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
        self.common = text.split(separator: "\n").map(String.init)
        dictionaryFile = dictionary
    }

    var isEmpty: Bool { common.isEmpty }
    func frequent(limit: Int) -> [String] { Array(common.prefix(limit)) }

    /// Words that start with what was typed, likeliest first, written with the typist's own capitals.
    func candidates(for typed: String, limit: Int) -> [String] {
        let prefix = typed.lowercased()
        guard !prefix.isEmpty else { return [] }
        var seen: Set<String> = [prefix]
        var matches = common.map { $0.lowercased() }.filter { $0.hasPrefix(prefix) && seen.insert($0).inserted }
        // A letter or two matches thousands of dictionary words, nearly all of them obscure.
        if matches.count < limit, prefix.count >= 3 {
            var low = 0, high = dictionary.count
            while low < high {
                let middle = (low + high) / 2
                if dictionary[middle] < prefix { low = middle + 1 } else { high = middle }
            }
            var rare: [String] = []
            while low < dictionary.count, dictionary[low].hasPrefix(prefix), rare.count < 400 {
                if seen.insert(dictionary[low]).inserted { rare.append(dictionary[low]) }
                low += 1
            }
            // No frequencies in the dictionary; shorter words are the better guess.
            matches += rare.sorted { $0.count == $1.count ? $0 < $1 : $0.count < $1.count }
        }
        return matches.prefix(limit).map { typed + $0.dropFirst(prefix.count) }
    }
}
