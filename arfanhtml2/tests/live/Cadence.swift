import WebKit

@MainActor var checkingCadence = false
@MainActor weak var cadenceView: WKWebView?

@MainActor func checkCadence(_ sidebar: WKWebView) async {
    let button = "document.querySelector('[data-app=\"tests2/cadence\"]')"
    guard (try? await sidebar.evaluateJavaScript("!!" + button) as? Bool) == true else { return }
    checkingCadence = true
    defer { checkingCadence = false }
    _ = try? await sidebar.evaluateJavaScript(button + ".click()")
    for _ in 0..<80 where cadenceView == nil { try? await Task.sleep(for:.milliseconds(50)) }
    guard let view = cadenceView else { print("Cadence did not load"); exit(1) }
    if ProcessInfo.processInfo.environment["TEST_LOCAL_SPEECH"] == "1" {
        let probe = """
        const status = path => fetch('http://localhost:26351/'+path, {headers:{Authorization:'Bearer fixture'}}).then(r=>r.status,()=>0);
        return [await status('tts'),await status('tts/fixture'),await status('tts?after=test'),await status('admin'),await status('ttsOther')];
        """
        let codes = try? await view.callAsyncJavaScript(probe,arguments:[:],in:nil,contentWorld:.page) as? [Int]
        guard codes == [401,401,401,0,0] else { print("Cadence endpoint filter: \(codes ?? [])"); exit(1) }
        print("Reached local TTS only; other endpoint requests blocked")
    }
    let test = """
    const link = document.querySelector('#native'), text = document.querySelector('#text');
    if (!link || !link.getClientRects().length || window.Shoo) return 'native link missing';
    text.value = 'draft';
    const reply = detail => window.dispatchEvent(new CustomEvent('cadence-login', {detail}));
    reply({error:'Sign-in cancelled.'});
    if (text.value !== 'draft' || !document.body.innerText.includes('Sign-in cancelled.')) return 'cancel failed';
    const original = window.fetch;
    let auth = false;
    window.fetch = async (url, options) => {
        auth = url === 'http://localhost:26351/tts' && options.headers.Authorization === 'Bearer fixture';
        return new Response(JSON.stringify({recordings:[],configured:true}));
    };
    reply({token:'fixture'});
    await new Promise(resolve => setTimeout(resolve,40));
    window.fetch = original;
    if (!link.hidden || !auth || text.value !== 'draft') return 'session failed';
    document.getElementById('out').click();
    if (link.hidden || text.value || localStorage.length || sessionStorage.length) return 'sign out failed';
    return 'ok';
    """
    let result = try? await view.callAsyncJavaScript(test,arguments:[:],in:nil,contentWorld:.page) as? String
    guard result == "ok" else { print("Cadence UI: \(result ?? "script failed")"); exit(1) }
    print("Cadence isolated login, cancelled draft, authenticated request and sign-out verified")
}
