import Foundation
import CryptoKit

func checkShoo(_ fixture: Library) throws {
    for app in SpeechApp.allCases { try checkSpeechApp(app, fixture) }
    let now = Date(timeIntervalSince1970:1_000)
    var sessions = SpeechSessions()
    sessions.set(SpeechSession(token:"stt",lifetime:30,now:now), for:.spool)
    precondition(sessions.token(for:.cadence,now:now) == nil)
    sessions.set(SpeechSession(token:"tts",lifetime:7200,now:now), for:.cadence)
    precondition(sessions.token(for:.spool,now:now.addingTimeInterval(29)) == "stt")
    precondition(sessions.token(for:.spool,now:now.addingTimeInterval(30)) == nil)
    precondition(sessions.token(for:.cadence,now:now.addingTimeInterval(31)) == "tts")
    precondition(sessions.token(for:.cadence,now:now.addingTimeInterval(3600)) == nil)
    print("Passed Shoo PKCE, callback, state, expiry and session isolation checks")
}

private func checkSpeechApp(_ app: SpeechApp, _ fixture: Library) throws {
    let flow = ShooRequest(app:app)
    let origin = switch app { case .cadence: "http://localhost:26355"; case .spool: "http://localhost:26359"; case .prism: "http://localhost:26360" }
    let fields = URLComponents(url:flow.authorize,resolvingAgainstBaseURL:false)!.queryItems!
    func value(_ name: String) -> String? { fields.first { $0.name == name }?.value }
    precondition(flow.authorize.host == "shoo.dev" && flow.authorize.path == "/authorize")
    precondition(value("client_id") == "origin:" + origin && value("pii") == "true")
    precondition(value("redirect_uri") == origin + "/shoo/callback")
    precondition(value("code_challenge_method") == "S256" && value("code_verifier") == nil)
    precondition(value("state") == flow.state && ShooRequest(app:app).state != flow.state)
    let base = "arfanhtml2-shoo://callback?state=" + flow.state
    let url = URL(string:base + "&code=test%2Bcode")!
    let request = try flow.exchange(url)
    let body = String(decoding:request.httpBody!,as:UTF8.self)
    precondition(request.httpMethod == "POST" && request.url?.absoluteString == "https://shoo.dev/token")
    precondition(body.contains("code=test%2Bcode") && request.value(forHTTPHeaderField:"Origin") == origin)
    let verifier = URLComponents(string:"?" + body)!.queryItems!.first { $0.name == "code_verifier" }!.value!
    let challenge = Data(SHA256.hash(data:Data(verifier.utf8))).base64EncodedString()
        .replacingOccurrences(of:"+",with:"-").replacingOccurrences(of:"/",with:"_").replacingOccurrences(of:"=",with:"")
    precondition(verifier.count == 43 && value("code_challenge") == challenge)
    precondition((try? ShooRequest(app:app).exchange(url)) == nil)
    for bad in [base,base+"&error=cancelled",base+"&code=",base+"&code=a&state=b",base+"&code=a&code=b",
                base+"&code=b#fragment", "https://callback?state=\(flow.state)&code=b", "arfanhtml2-shoo://other?state=\(flow.state)&code=b"] {
        precondition((try? flow.exchange(URL(string:bad)!)) == nil)
    }
    precondition(SpeechApp.trusted(fixture,id:app.id,entry:fixture.resolve(app.id+"/index.html")!) == nil)
    let page = app.callbackFile(fixture)
    try FileManager.default.createDirectory(at:page.deletingLastPathComponent(),withIntermediateDirectories:true)
    try Data("callback".utf8).write(to:page)
    let site = LibrarySite(library:fixture,appIDs:[app.id],callbackOnly:app)
    precondition(site.asset("/shoo/callback?code=test") != nil)
    for path in ["/", "/shoo/callback/", Library.mount + app.id + "/shoo/callback/index.html"] {
        precondition(site.asset(path) == nil)
    }
}
