#if SELFTEST
import Foundation

/// The Feedback window's request and replies, without a network: the bundled
/// address, the request body, the limits the server keeps, retries reusing
/// their id, and each answer in plain words. Nothing here sends anything.
@MainActor
enum FeedbackSelfTest {
    static func run() -> [String] {
        var failures: [String] = []
        func expect(_ condition: @autoclosure () -> Bool, _ message: String) { if !condition() { failures.append("Feedback: " + message) } }

        // The address, from Resources/Feedback.yaml.
        let bundled = FeedbackConfiguration.bundled
        expect(bundled.feedbackURL?.absoluteString == "https://cf4.arfanc.workers.dev/api/app_feedback1/arfanmenu3/feedback",
               "the bundled file points at cf4's Mac App Feedback for arfanmenu3")
        expect(FeedbackConfiguration.parse("endpoint: http://example.com/x").endpoint == nil, "an http address is refused")
        expect(FeedbackConfiguration.parse("endpoint:").endpoint == nil, "an empty address turns feedback off")
        expect(FeedbackConfiguration.parse("endpoint: not a url").endpoint == nil, "a typo turns feedback off")
        expect(FeedbackConfiguration.parse("# only a comment").endpoint == nil, "a file without endpoint turns feedback off")
        expect(FeedbackConfiguration.parse("endpoint: https://example.com/a # note").feedbackURL?.absoluteString == "https://example.com/a/feedback",
               "a comment after the address is ignored")

        // The request.
        let id = Feedback.newID()
        expect(Feedback.isValidID(id), "a new id is 8–64 URL-safe characters")
        expect(!Feedback.isValidID("short") && !Feedback.isValidID("has space in it") && !Feedback.isValidID(String(repeating: "a", count: 65)),
               "ids the server refuses are refused here too")
        if case .success(let request) = Feedback.request(message: "  Great app!\n", name: " Arfan ", id: id, configuration: bundled) {
            expect(request.httpMethod == "POST", "it posts")
            expect(request.url == bundled.feedbackURL, "it posts to the feedback address")
            expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json", "the body is JSON")
            let body = request.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: String] }
            expect(body == ["id": id, "message": "Great app!", "name": "Arfan"], "the body is {id, message, name}, trimmed")
        } else {
            expect(false, "a normal message builds a request")
        }
        func problem(_ message: String, _ name: String = "", id: String = id, _ configuration: FeedbackConfiguration = bundled) -> Feedback.Problem? {
            if case .failure(let problem) = Feedback.request(message: message, name: name, id: id, configuration: configuration) { return problem }
            return nil
        }
        expect(problem("  \n ") == .emptyMessage, "an empty message is refused")
        expect(problem(String(repeating: "a", count: 4000)) == nil, "4,000 characters is allowed")
        expect(problem(String(repeating: "a", count: 4001)) == .messageTooLong, "4,001 characters is refused")
        expect(problem(String(repeating: "😀", count: 2001)) == .messageTooLong, "characters are counted as the server counts them")
        expect(problem("hi", String(repeating: "n", count: 100)) == nil, "a 100-character name is allowed")
        expect(problem("hi", String(repeating: "n", count: 101)) == .nameTooLong, "a 101-character name is refused")
        expect(problem("hi", id: "bad id") == .badID, "a bad id is refused")
        expect(problem("hi", "", FeedbackConfiguration(endpoint: nil)) == .notConfigured, "with no address nothing is sent")

        // Retries keep their id; new text gets a new one.
        var attempt = Feedback.Attempt()
        let first = attempt.id(message: "Hello", name: "")
        expect(attempt.id(message: "Hello ", name: " ") == first, "pressing Send again on the same text reuses the id")
        let edited = attempt.id(message: "Hello there", name: "")
        expect(edited != first, "changed text gets a new id")
        attempt.reset()
        expect(attempt.id(message: "Hello there", name: "") != edited, "after a message got through, the next starts fresh")

        // Replies.
        func reply(_ status: Int?, _ json: String = "", failed: Bool = false) -> Feedback.Outcome {
            Feedback.outcome(status: status, body: Data(json.utf8), failed: failed)
        }
        expect(reply(200, #"{"accepted":true,"duplicate":false}"#) == .sent, "accepted is sent")
        expect(reply(200, #"{"accepted":true,"duplicate":true}"#) == .alreadySent, "a duplicate means an earlier try got through")
        expect(reply(200, "<html>") == .serverTrouble, "a 200 without accepted is not taken as sent")
        expect(reply(429, #"{"error":"rate limited"}"#) == .tooFast, "429 rate limited asks to wait a minute")
        expect(reply(429, #"{"error":"too many messages today"}"#) == .tooManyToday, "429 today says try tomorrow")
        expect(reply(400, #"{"error":"bad"}"#) == .refused, "400 is refused")
        expect(reply(500) == .serverTrouble, "500 is server trouble")
        expect(reply(nil, failed: true) == .offline, "no answer is offline")
        expect(Feedback.Outcome.sent.succeeded && Feedback.Outcome.alreadySent.succeeded && !Feedback.Outcome.tooFast.succeeded,
               "only sent and already sent count as success")
        expect([Feedback.Outcome.sent, .alreadySent, .tooFast, .tooManyToday, .refused, .serverTrouble, .offline].allSatisfy { !$0.text.isEmpty },
               "every answer has words")
        return failures
    }
}
#endif
