import Foundation
import CryptoKit

func checkShoo(_ fixture: Library) throws {
    let flow = ShooRequest()
    let fields = URLComponents(url:flow.authorize,resolvingAgainstBaseURL:false)!.queryItems!
    func value(_ name: String) -> String? { fields.first { $0.name == name }?.value }
    precondition(flow.authorize.host == "shoo.dev" && flow.authorize.path == "/authorize")
    precondition(value("client_id") == "origin:http://localhost:26355" && value("pii") == "true")
    precondition(value("redirect_uri") == "http://localhost:26355/shoo/callback")
    precondition(value("code_challenge_method") == "S256" && value("code_verifier") == nil)
    precondition(value("state") == flow.state && ShooRequest().state != flow.state)
    let base = "arfanhtml2-shoo://callback?state=" + flow.state
    let url = URL(string:base + "&code=test%2Bcode")!
    let request = try flow.exchange(url)
    let body = String(decoding:request.httpBody!,as:UTF8.self)
    precondition(request.httpMethod == "POST" && request.url?.absoluteString == "https://shoo.dev/token")
    precondition(body.contains("code=test%2Bcode") && request.value(forHTTPHeaderField:"Origin") == Cadence.origin)
    let verifier = URLComponents(string:"?" + body)!.queryItems!.first { $0.name == "code_verifier" }!.value!
    let challenge = Data(SHA256.hash(data:Data(verifier.utf8))).base64EncodedString()
        .replacingOccurrences(of:"+",with:"-").replacingOccurrences(of:"/",with:"_").replacingOccurrences(of:"=",with:"")
    precondition(verifier.count == 43 && value("code_challenge") == challenge)
    precondition((try? ShooRequest().exchange(url)) == nil)
    for bad in [base,base+"&error=cancelled",base+"&code=",base+"&code=a&state=b",base+"&code=a&code=b",
                base+"&code=b#fragment", "https://callback?state=\(flow.state)&code=b", "arfanhtml2-shoo://other?state=\(flow.state)&code=b"] {
        precondition((try? flow.exchange(URL(string:bad)!)) == nil)
    }
    precondition(!Cadence.allowed(fixture,id:Cadence.id,entry:fixture.resolve(Cadence.id+"/index.html")!))
    let page = Cadence.callbackFile(fixture)
    try FileManager.default.createDirectory(at:page.deletingLastPathComponent(),withIntermediateDirectories:true)
    try Data("callback".utf8).write(to:page)
    let site = LibrarySite(library:fixture,appIDs:[Cadence.id],callbackOnly:true)
    precondition(site.asset("/shoo/callback?code=test") != nil)
    for path in ["/", "/shoo/callback/", Library.mount + Cadence.id + "/shoo/callback/index.html"] {
        precondition(site.asset(path) == nil)
    }
    print("Passed Shoo PKCE, callback, state and library isolation checks")
}
