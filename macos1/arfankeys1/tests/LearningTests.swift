import AppKit

func learningSelfTest() throws {
    func check(_ value: @autoclosure () -> Bool, _ message: String) throws {
        if !value() { throw LayoutError("Learning: " + message) }
    }
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ArfanKeys1-learning-" + UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = folder.appendingPathComponent("learned.json")
    let learned = LearnedVocabulary(url: file)
    let tracker = WordTracker()
    tracker.isSecure = { false }
    tracker.keepsContext = true
    tracker.learnsWords = true
    tracker.learning.commit = { learned.record($0, after: $1) }
    tracker.typed("we use ArfanKeys ")
    tracker.reset()
    tracker.typed("we use ArfanKeys ")
    try check(learned.snapshot.words["arfankeys"]?.count == 2, "completed words count once")
    try check(learned.snapshot.sequences["we use arfankeys"]?.count == 2, "trigrams are learned")
    try check(learned.candidates(context: "we use ", prefix: "").first == "ArfanKeys", "context promotes a learned name")
    tracker.typed("Arfa")
    tracker.accept("ArfanKeys")
    try check(learned.snapshot.words["arfa"] == nil && learned.snapshot.words["arfankeys"]?.count == 3, "accept learns only the completed suggestion")
    let before = learned.revision
    tracker.adopt("this is preexisting document text ")
    tracker.adopt("this is preexisting document text ")
    try check(learned.revision == before, "AX snapshots never train or double count")
    tracker.isSecure = { true }
    tracker.typed("passwordword ")
    tracker.accept("anothersecret")
    try check(learned.revision == before, "secure input never learns")
    tracker.isSecure = { false }
    tracker.reset()
    tracker.typed("https://example.com person@example.com sk-secret-token 123456 ")
    try check(learned.revision == before, "URL, email, token-like and numeric strings are excluded")
    tracker.typed("edti")
    tracker.deleteBackward(); tracker.deleteBackward()
    tracker.typed("it ")
    try check(learned.snapshot.words["edit"]?.count == 1 && learned.snapshot.words["edti"] == nil, "edits before completion do not learn typos")
    tracker.learnsWords = false
    tracker.typed("pausedword ")
    try check(learned.snapshot.words["pausedword"] == nil, "pause prevents collection")
    tracker.learnsWords = true
    tracker.reset()
    tracker.learning.allow = { false }
    tracker.typed("blockedword ")
    tracker.learning.allow = { true }
    tracker.typed("allowedword ")
    try check(learned.snapshot.words["blockedword"] == nil && learned.snapshot.sequences["blockedword allowedword"] == nil,
              "denied focus clears learning history too")
    tracker.reset()
    tracker.typed("yesterday ")
    tracker.reset()
    tracker.typed("tomorrow ")
    try check(learned.snapshot.sequences["yesterday tomorrow"] == nil, "cursor/app resets break sequences")
    learned.flush()
    let reloaded = LearnedVocabulary(url: file)
    try check(reloaded.snapshot.words["arfankeys"]?.count == 3 && reloaded.snapshot.sequences["we use arfankeys"]?.count == 2, "data persists across launches")
    let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
    try check((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o600, "personal file permissions")
    let raw = try JSONSerialization.jsonObject(with: Data(reloaded.rawJSON().utf8)) as? [String: Any]
    try check(raw?["words"] != nil && raw?["sequences"] != nil && raw?["context"] == nil, "raw inspector includes counts but no transcripts")
    let builder = LocalCandidateBuilder()
    let choices = builder.candidates(context: "i want to do a major ", word: "", personal: reloaded, dictionary: .shared, spelling: [])
    try check(choices.prefix(6).contains("upgrade") && choices.contains("change") && choices.count <= 64, "cold-start candidates fit the user's major-upgrade example")
    let personalChoices = builder.candidates(context: "we use ", word: "Arf", personal: reloaded, dictionary: .shared, spelling: ["ArfanKeys"])
    try check(personalChoices.first == "ArfanKeys" && personalChoices.filter { $0 == "ArfanKeys" }.count == 1, "learned prefix matching and deduplication")
    let query = PredictionQuery(context: "we use ", word: "Arf", candidates: personalChoices, picksFew: true)
    let request = try PredictionService.request(.jev, query: query, key: "FAKE")
    let body = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any]
    let criteria = ((body["questions"] as? [String: Any])?["word"] as? [String: Any])?["criteria"] as? [String: String]
    try check(criteria?["ArfanKeys"] != nil, "Jev is actually offered the learned candidate")
    reloaded.remove(word: "ArfanKeys")
    try check(reloaded.snapshot.words["arfankeys"] == nil && !reloaded.snapshot.sequences.keys.contains { $0.contains("arfankeys") }, "forget removes dependent sequences")
    reloaded.clear()
    try check(LearnedVocabulary(url: file).snapshot.words.isEmpty, "clear is persisted immediately")
    let bad = folder.appendingPathComponent("bad.json")
    try Data("broken".utf8).write(to: bad)
    try check(LearnedVocabulary(url: bad).problem != nil, "corruption is reported without crashing")

    let panel = KeyboardPanelController(engine: KeyboardEngine(output: RecordingOutput()) { _, _, _, _ in nil }, remembersFrame: false, vocabulary: learned)
    panel.tracker.isSecure = { false }
    panel.allowsLearning = { true }
    panel.tracker.keepsContext = true
    panel.tracker.learnsWords = true
    panel.setShowsSuggestions(true)
    panel.tracker.typed("i want to do a major ")
    try check(panel.predictor.provider == .off && panel.suggestionBar.suggestions.prefix(6).contains("upgrade"), "local next-word predictions work immediately with AI off")
    panel.predictor.predictsNextWord = false
    panel.refreshSuggestions()
    try check(panel.suggestionBar.suggestions.isEmpty, "next-word preference affects local suggestions")
    try check(panel.panel.level.rawValue == Int(CGWindowLevelForKey(.assistiveTechHighWindow)) && !panel.panel.canBecomeKey,
              "keyboard uses assistive level without taking focus")
    panel.menuTracking = true
    try check(panel.panel.level == .floating, "own menu remains accessible")
    panel.menuTracking = false
    panel.settingsActive = true
    try check(panel.panel.level == .floating, "Settings remains accessible")
    panel.settingsActive = false
    panel.aboveLaunchers = false
    try check(panel.panel.level == .floating, "high level can be disabled")
    learned.flush()
}
