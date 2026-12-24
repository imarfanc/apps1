import Foundation

/// Where feedback goes, read from `Resources/Feedback.yaml`. Only an `https`
/// address with a host counts; anything else turns feedback off rather than
/// sending somewhere unexpected.
struct FeedbackConfiguration: Equatable {
    var endpoint: URL?

    /// The address messages are posted to, and the public list is read from.
    var feedbackURL: URL? { endpoint?.appendingPathComponent("feedback") }

    static func parse(_ text: String) -> FeedbackConfiguration {
        guard let root = try? YAML.parse(text) as? [String: Any],
              let raw = root["endpoint"] as? String,
              let url = URL(string: raw.trimmingCharacters(in: .whitespaces)),
              url.scheme?.lowercased() == "https", url.host?.isEmpty == false,
              url.query == nil, url.fragment == nil else { return FeedbackConfiguration(endpoint: nil) }
        return FeedbackConfiguration(endpoint: url)
    }

    static let bundled: FeedbackConfiguration = {
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return FeedbackConfiguration(endpoint: nil) }
        return parse(text)
    }()

    static var file: URL {
        #if SELFTEST
        URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources/Feedback.yaml")
        #else
        Bundle.main.resourceURL?.appendingPathComponent("Feedback.yaml") ?? URL(fileURLWithPath: "/nonexistent")
        #endif
    }
}

/// Builds the one request the Feedback window sends and reads the reply, kept
/// apart from the window so the self-test can check both without a network.
/// The server (cf4 `worker/app-feedback.ts`) takes `{id, message, name}`:
/// an 8–64 character URL-safe id that a retry reuses, a message of 1–4,000
/// characters and a name of up to 100, both counted as JavaScript does.
enum Feedback {
    static let maxMessage = 4000
    static let maxName = 100

    /// A fresh id for one message: a lowercase UUID, 36 URL-safe characters.
    static func newID() -> String { UUID().uuidString.lowercased() }

    static func isValidID(_ id: String) -> Bool {
        (8...64).contains(id.count) && id.unicodeScalars.allSatisfy {
            CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-").contains($0)
        }
    }

    /// The id for the message being sent. Pressing Send again on the same
    /// text, after a try that failed or never answered, reuses it, so the
    /// server keeps one copy; changed text is a new message with a new id.
    struct Attempt {
        private(set) var id: String?
        private var text: [String] = []

        mutating func id(message: String, name: String) -> String {
            let current = [Feedback.trimmed(message), Feedback.trimmed(name)]
            if let id, current == text { return id }
            let fresh = Feedback.newID()
            id = fresh
            text = current
            return fresh
        }

        /// After a message got through, the next one starts fresh.
        mutating func reset() { id = nil; text = [] }
    }

    /// Why a message cannot be sent yet, in the words the window shows.
    enum Problem: Error, Equatable {
        case notConfigured, emptyMessage, messageTooLong, nameTooLong, badID

        var text: String {
            switch self {
            case .notConfigured: return "Feedback is turned off in this copy of ArfanMenu3."
            case .emptyMessage: return "Write a message first."
            case .messageTooLong: return "The message is too long. It can be up to 4,000 characters."
            case .nameTooLong: return "The name is too long. It can be up to 100 characters."
            case .badID: return "Something went wrong preparing the message. Close the window and try again."
            }
        }
    }

    /// Characters as the server counts them (JavaScript's `length`).
    static func length(_ text: String) -> Int { text.utf16.count }

    static func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    static func request(message: String, name: String, id: String,
                        configuration: FeedbackConfiguration) -> Result<URLRequest, Problem> {
        let message = trimmed(message), name = trimmed(name)
        guard let url = configuration.feedbackURL else { return .failure(.notConfigured) }
        guard !message.isEmpty else { return .failure(.emptyMessage) }
        guard length(message) <= maxMessage else { return .failure(.messageTooLong) }
        guard length(name) <= maxName else { return .failure(.nameTooLong) }
        guard isValidID(id) else { return .failure(.badID) }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = try? JSONSerialization.data(withJSONObject: ["id": id, "message": message, "name": name],
                                                       options: [.sortedKeys])
        return .success(request)
    }

    /// What came back, in plain words.
    enum Outcome: Equatable {
        case sent
        /// The server already had this id: an earlier try got through.
        case alreadySent
        case tooFast
        case tooManyToday
        case refused
        case serverTrouble
        case offline

        var succeeded: Bool { self == .sent || self == .alreadySent }

        var text: String {
            switch self {
            case .sent: return "Sent. Thank you! It is now on the public feedback page."
            case .alreadySent: return "Sent. Thank you! (An earlier try had already got through.)"
            case .tooFast: return "Too many messages in a minute. Wait a minute, then press Send again."
            case .tooManyToday: return "The feedback page has had too many messages today. Try again tomorrow; your text is still here."
            case .refused: return "The feedback page did not accept this message. Your text is still here."
            case .serverTrouble: return "The feedback page is having trouble. Your text is still here; press Send again in a little while."
            case .offline: return "Could not reach the feedback page. Check the internet connection, then press Send again."
            }
        }
    }

    static func outcome(status: Int?, body: Data?, failed: Bool) -> Outcome {
        guard !failed, let status else { return .offline }
        let reply = body.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        switch status {
        case 200..<300:
            guard reply["accepted"] as? Bool == true else { return .serverTrouble }
            return reply["duplicate"] as? Bool == true ? .alreadySent : .sent
        case 429:
            return (reply["error"] as? String)?.contains("today") == true ? .tooManyToday : .tooFast
        case 400..<500: return .refused
        default: return .serverTrouble
        }
    }

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 30
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        return URLSession(configuration: configuration)
    }()

    /// Sends one message and reports back on the main queue.
    static func send(_ request: URLRequest, completion: @escaping @MainActor (Outcome) -> Void) {
        session.dataTask(with: request) { data, response, error in
            let result = outcome(status: (response as? HTTPURLResponse)?.statusCode, body: data, failed: error != nil)
            DispatchQueue.main.async { MainActor.assumeIsolated { completion(result) } }
        }.resume()
    }
}
