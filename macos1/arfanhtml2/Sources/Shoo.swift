import AppKit
import AuthenticationServices
import CryptoKit

// Fixed, separate OAuth audiences and API permissions. Library manifests cannot opt in.
enum SpeechApp: String, Sendable, CaseIterable {
    case cadence, spool, prism
    var id: String { "tests2/" + rawValue }
    var port: UInt16 { switch self { case .cadence: 26355; case .spool: 26359; case .prism: 26360 } }
    var origin: String { "http://localhost:\(port)" }
    var agent: String { "ArfanHtml2-\(rawValue.capitalized)/1" }
    var apiPattern: String {
        let route = switch self { case .cadence: "tts"; case .spool: "stt"; case .prism: "images" }
        return route + "([/?].*)?"
    }
    static let callback = "/shoo/callback"
    static let scheme = "arfanhtml2-shoo"
    static func trusted(_ library: Library, id: String, entry: URL) -> Self? {
        guard library.folder.path == Library.defaultFolders[0].resolvingSymlinksInPath().path,
              entry == library.resolve(id + "/index.html") else { return nil }
        return allCases.first { $0.id == id }
    }
    func callbackFile(_ library: Library) -> URL {
        library.folder.appending(path:"APPS/" + id + Self.callback + "/index.html")
    }
}

private extension Data {
    var base64URL: String {
        base64EncodedString().replacingOccurrences(of:"+",with:"-")
            .replacingOccurrences(of:"/",with:"_").replacingOccurrences(of:"=",with:"")
    }
}

struct ShooRequest {
    let state = "ah2-" + UUID().uuidString
    private let verifier = SymmetricKey(size:.bits256).withUnsafeBytes { Data($0).base64URL }
    let app: SpeechApp
    private var client: String { "origin:" + app.origin }
    private var redirect: String { app.origin + SpeechApp.callback }
    var authorize: URL {
        var url = URLComponents(string:"https://shoo.dev/authorize")!
        url.queryItems = [URLQueryItem(name:"client_id",value:client), .init(name:"redirect_uri",value:redirect),
            .init(name:"state",value:state), .init(name:"pii",value:"true"),
            .init(name:"code_challenge_method",value:"S256"),
            .init(name:"code_challenge",value:Data(SHA256.hash(data:Data(verifier.utf8))).base64URL)]
        return url.url!
    }
    func exchange(_ url: URL) throws -> URLRequest {
        guard let parts = URLComponents(url:url,resolvingAgainstBaseURL:false),
              parts.scheme == SpeechApp.scheme, parts.host == "callback", parts.path.isEmpty,
              parts.user == nil, parts.password == nil, parts.port == nil, parts.fragment == nil,
              let items = parts.queryItems, items.count == 2,
              items.contains(URLQueryItem(name:"state",value:state)),
              let code = items.first(where:{$0.name == "code"})?.value, !code.isEmpty, code.utf8.count <= 4096
        else { throw Problem("Google sign-in did not complete. Try again.") }
        let form = ["grant_type":"authorization_code", "client_id":client, "redirect_uri":redirect,
                    "code":code, "code_verifier":verifier]
        let safe = CharacterSet.alphanumerics.union(CharacterSet(charactersIn:"-._~"))
        var request = URLRequest(url:URL(string:"https://shoo.dev/token")!,timeoutInterval:15)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField:"Content-Type")
        request.setValue(app.origin,forHTTPHeaderField:"Origin")
        request.httpBody = Data(form.map { $0.key + "=" + $0.value.addingPercentEncoding(withAllowedCharacters:safe)! }.joined(separator:"&").utf8)
        return request
    }
}

private final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

// Only a successful native token exchange populates the cache. Don't write credentials to
// disk or give one app the other's token. The Worker remains the authority on validity.
struct SpeechSession {
    let token: String
    let expires: Date
    init(token: String, lifetime: Int, now: Date = Date()) {
        self.token = token
        expires = now.addingTimeInterval(TimeInterval(min(lifetime, 3600)))
    }
}

struct SpeechSessions {
    private var sessions = [SpeechApp:SpeechSession]()
    mutating func set(_ session: SpeechSession?, for app: SpeechApp) { sessions[app] = session }
    mutating func token(for app: SpeechApp, now: Date = Date()) -> String? {
        guard let session = sessions[app] else { return nil }
        if session.expires <= now { sessions[app] = nil; return nil }
        return session.token
    }
}

@MainActor final class ShooLogin: NSObject, ASWebAuthenticationPresentationContextProviding {
    private let window: NSWindow
    private let request: ShooRequest
    private var listener: LibraryServer?
    private var session: ASWebAuthenticationSession?
    private var task: Task<Void,Never>?
    private var deadline: Task<Void,Never>?
    private let http = URLSession(configuration:.ephemeral,delegate:NoRedirects(),delegateQueue:nil)
    private var completion: ((SpeechSession?,String?) -> Void)?

    init(window: NSWindow, app: SpeechApp) { self.window = window; request = ShooRequest(app:app) }
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor { window }

    func start(_ library: Library, completion: @escaping (SpeechSession?,String?) -> Void) {
        self.completion = completion
        deadline = Task { [weak self] in
            do { try await Task.sleep(for:.seconds(300)) } catch { return }
            self?.finish(error:"Sign-in timed out. Try again.")
        }
        // Host only the callback while signing in. If the preview owns the port,
        // use it only after checking the exact callback page. Never change origin.
        do {
            listener = try LibraryServer(library, callbackOnly:request.app) { [weak self] error in
                guard let self, self.completion != nil else { return }
                if error == nil { self.present() } else { self.checkPreview(library) }
            }
        } catch { checkPreview(library) }
    }
    private func checkPreview(_ library: Library) {
        task = Task { [weak self] in
            guard let self else { return }
            let url = URL(string:request.app.origin + SpeechApp.callback)!
            do {
                let expected = try Library.read(request.app.callbackFile(library),limit:16384)
                let (data,response) = try await http.data(for:URLRequest(url:url,timeoutInterval:3))
                guard (response as? HTTPURLResponse)?.statusCode == 200, data == expected else { throw URLError(.badServerResponse) }
                present()
            } catch { finish(error:"Port \(request.app.port) is busy. Stop the other server and try again.") }
        }
    }
    private func present() {
        guard completion != nil, session == nil else { return }
        // AuthenticationServices completes on an arbitrary XPC queue. An implicit
        // @MainActor closure traps there before its Task can hop to the UI.
        let login = ASWebAuthenticationSession(url:request.authorize,callback:.customScheme(SpeechApp.scheme)) { @Sendable [weak self] url, error in
            let cancelled = (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin
            Task { @MainActor in
                guard let self, self.completion != nil else { return }
                self.listener?.stop()
                guard let url else { self.finish(error:cancelled ? "Sign-in cancelled." : "Google sign-in failed. Try again."); return }
                self.redeem(url)
            }
        }
        login.presentationContextProvider = self
        session = login
        if !login.start() { finish(error:"macOS could not open Google sign-in.") }
    }
    private func redeem(_ url: URL) {
        struct Token: Decodable { let id_token, token_type, pairwise_sub: String; let expires_in: Int }
        task = Task { [weak self] in
            guard let self else { return }
            do {
                let (data,response) = try await http.data(for:request.exchange(url))
                guard (response as? HTTPURLResponse)?.statusCode == 200,
                      let answer = try? JSONDecoder().decode(Token.self,from:data), answer.token_type == "Bearer",
                      !answer.pairwise_sub.isEmpty, !answer.id_token.isEmpty, answer.expires_in > 0 else { throw URLError(.badServerResponse) }
                // backend1 verifies this ID token and its audience before returning any recordings.
                finish(identity:SpeechSession(token:answer.id_token,lifetime:answer.expires_in))
            } catch { finish(error:"Shoo could not finish sign-in. Try again.") }
        }
    }
    func cancel() {
        completion = nil
        task?.cancel(); deadline?.cancel(); listener?.stop(); session?.cancel(); http.invalidateAndCancel()
    }
    private func finish(identity: SpeechSession? = nil, error: String? = nil) {
        let deliver = completion
        cancel()
        deliver?(identity,error)
    }
}
