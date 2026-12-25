import Foundation

func dataBackupSelfTest() throws {
    func check(_ value: @autoclosure () throws -> Bool, _ message: String) throws {
        if try !value() { throw LayoutError("Data backup: " + message) }
    }
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ArfanKeys1-backup-" + UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let suite = "io.github.imarfanc.arfankeys1.backup-tests." + UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let settings = Settings(defaults: defaults)
    settings.usageTotals = [.jev: PredictionUsage(sent: 10, answered: 8, tokensIn: 300, tokensOut: 90)]
    let source = LearnedVocabulary(url: nil)
    source.now = { Date(timeIntervalSince1970: 1_700_000_000) }
    source.record("ArfanKeys", after: ["we", "use"])
    source.record("ArfanKeys", after: ["we", "use"])
    let backup = DataBackup(vocabulary: source, settings: settings, includeUsage: true)
    let exported = folder.appendingPathComponent("backup.json")
    try backup.write(to: exported)
    let decoded = try DataBackup.read(from: exported)
    try check(decoded.learned.words["arfankeys"]?.count == 2 && decoded.learned.sequences["we use arfankeys"]?.count == 2,
              "words and sequences survive export/import")
    try check(decoded.usageTotals?["jev"] == settings.usageTotals[.jev], "all-time requests, answers and tokens survive")
    let json = try JSONSerialization.jsonObject(with: Data(contentsOf: exported)) as! [String: Any]
    try check(Set(json.keys) == ["format", "version", "exportedAt", "learned", "usageTotals"], "export contains only the documented data, no settings/keys")
    let permissions = try FileManager.default.attributesOfItem(atPath: exported.path)[.posixPermissions] as? NSNumber
    try check(permissions?.intValue == 0o600, "backup has owner-only file permissions")
    let destination = LearnedVocabulary(url: folder.appendingPathComponent("learned.json"))
    destination.now = { Date(timeIntervalSince1970: 1_700_000_100) }
    destination.record("arfankeys", after: [])
    destination.record("existing", after: [])
    settings.usageTotals = [.jev: PredictionUsage(sent: 12, answered: 6, tokensIn: 400, tokensOut: 20),
                            .apple: PredictionUsage(sent: 2, answered: 1)]
    settings.learnWords = false
    try decoded.apply(to: destination, settings: settings, includeUsage: true)
    try check(destination.snapshot.words["existing"] != nil && destination.snapshot.words["arfankeys"]?.count == 2
              && destination.snapshot.words["arfankeys"]?.text == "arfankeys", "merge retains current words and newer spelling with higher counts")
    try check(settings.usageTotals[.jev] == PredictionUsage(sent: 12, answered: 8, tokensIn: 400, tokensOut: 90)
              && settings.usageTotals[.apple]?.sent == 2 && !settings.learnWords, "usage merges by maxima; other providers and settings survive")
    let once = destination.rawJSON(), totals = settings.usageTotals
    try decoded.apply(to: destination, settings: settings, includeUsage: true)
    try check(destination.rawJSON() == once && settings.usageTotals == totals, "repeated import does not double count")
    try check(LearnedVocabulary(url: destination.url).rawJSON() == once, "merged learning is durable before success is reported")
    let predictor = Predictor()
    predictor.totals = settings.usageTotals
    try check(predictor.totals[.jev]?.sent == 12 && predictor.session.isEmpty, "restoring all-time totals leaves this session alone")

    let learningOnly = DataBackup(vocabulary: source, settings: settings, includeUsage: false)
    try check(try DataBackup.decode(learningOnly.encoded()).usageTotals == nil, "usage can be excluded from export")
    settings.usageTotals = [:]
    try decoded.apply(to: destination, settings: settings, includeUsage: false)
    try check(settings.usageTotals.isEmpty, "usage can be excluded from import")
    let raw = try DataBackup.decode(Data(source.rawJSON().utf8))
    let legacy = try DataBackup.decode(JSONEncoder().encode(source.snapshot))
    try check(raw.usageTotals == nil && raw.learned.words.count == 1 && legacy.learned.sequences.count == 2,
              "Raw JSON and the original on-disk numeric dates import")
    try raw.apply(to: destination, settings: settings, includeUsage: true)
    try check(settings.usageTotals.isEmpty, "learning-only files cannot erase usage")

    func rejects(_ change: (inout [String: Any]) -> Void) throws {
        var invalid = json
        change(&invalid)
        do { _ = try DataBackup.decode(JSONSerialization.data(withJSONObject: invalid)) }
        catch { return }
        throw LayoutError("Data backup: accepted an invalid file")
    }
    try rejects { $0["version"] = 99 }
    try rejects { $0["format"] = "AnotherApp" }
    try rejects { $0["usageTotals"] = ["jev": ["sent": -1, "answered": 0, "tokensIn": 0, "tokensOut": 0]] }
    try rejects { $0["usageTotals"] = ["jev": ["sent": 1, "answered": 2, "tokensIn": 0, "tokensOut": 0]] }
    try rejects { $0["usageTotals"] = ["unknown": ["sent": 1, "answered": 0, "tokensIn": 0, "tokensOut": 0]] }
    try rejects { $0["learned"] = ["version": 1, "words": ["bad": ["text": "mismatch", "count": 1, "lastUsed": "2026-10-15T00:00:00Z"]], "sequences": [:]] }
    try rejects { $0["learned"] = ["version": 1, "words": [:], "sequences": ["a b c d": ["text": "a b c d", "count": 1, "lastUsed": "2026-10-15T00:00:00Z"]]] }
    do {
        _ = try DataBackup.decode(Data(repeating: 0, count: DataBackup.maximumBytes + 1))
        throw NSError(domain: "BackupTest", code: 1)
    } catch is LayoutError {} // Oversized input rejected before parsing.
    try check(destination.rawJSON() == once && settings.usageTotals.isEmpty, "invalid input does not mutate current data")

    let blocker = folder.appendingPathComponent("not-a-directory")
    try Data("blocker".utf8).write(to: blocker)
    let unwritable = LearnedVocabulary(url: blocker.appendingPathComponent("learned.json"))
    do {
        try decoded.apply(to: unwritable, settings: settings, includeUsage: true)
        throw LayoutError("Data backup: import should fail when persistence fails")
    } catch {
        try check(unwritable.snapshot.words.isEmpty && settings.usageTotals.isEmpty, "failed persistence changes neither learning nor usage")
    }
}
