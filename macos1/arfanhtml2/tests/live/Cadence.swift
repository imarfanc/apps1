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
    if ProcessInfo.processInfo.environment["TEST_LIVE_SPEECH"] == "1" {
        let probe = """
        const status = (path, origin='https://backend1.arfanc.com') => fetch(origin+'/'+path, {headers:{Authorization:'Bearer fixture'}}).then(r=>r.status,()=>0);
        return [await status('tts'),await status('tts/fixture'),await status('tts?after=test'),await status('stt'),await status('admin'),await status('ttsOther'), await status('tts','http://localhost:26351')];
        """
        let codes = try? await view.callAsyncJavaScript(probe,arguments:[:],in:nil,contentWorld:.page) as? [Int]
        guard codes == [401,401,401,0,0,0,0] else { print("Cadence endpoint filter: \(codes ?? [])"); exit(1) }
        print("Reached live TTS only; local API and unrelated endpoints blocked")
    }
    (view.navigationDelegate as? Page)?.sessions.set(SpeechSession(token:"first",lifetime:60),for:.cadence)
    let test = """
    const link = document.querySelector('#native'), text = document.querySelector('#text');
    if (!link || !link.getClientRects().length || window.Shoo) return 'native link missing';
    text.value = 'draft';
    const reply = detail => window.dispatchEvent(new CustomEvent('cadence-login', {detail}));
    reply({error:'Sign-in cancelled.'});
    if (text.value !== 'draft' || !document.body.innerText.includes('Sign-in cancelled.')) return 'cancel failed';
    const original = window.fetch;
    const profile = { name:'Zoë Test', email:'zoe@example.com' };
    const payload = btoa(String.fromCharCode(...new TextEncoder().encode(JSON.stringify(profile))));
    const token = 'test.' + payload.replaceAll('+','-').replaceAll('/','_').replaceAll('=','') + '.test';
    const byId = id => document.getElementById(id);
    let auth = false;
    window.fetch = async (url, options) => {
        auth = url === 'https://backend1.arfanc.com/tts' && options.headers.Authorization === 'Bearer ' + token;
        return new Response(JSON.stringify({recordings:[],configured:true,provider:'gemini',model:'mock-tts'}));
    };
    reply({token});
    await new Promise(resolve => setTimeout(resolve,40));
    window.fetch = original;
    if (!link.hidden || !auth || text.value !== 'draft') return 'session failed';
    if (byId('account').hidden || byId('name').textContent !== profile.name || byId('email').textContent !== profile.email) return 'profile missing';
    if (byId('engine').hidden || byId('provider').textContent !== 'Google Gemini API' || byId('model').textContent !== 'mock-tts') return 'API missing';
    byId('out').click();
    if (!byId('account').hidden || byId('email').textContent || byId('name').textContent || !byId('engine').hidden) return 'stale user or API';
    if (link.hidden || text.value || localStorage.length || sessionStorage.length) return 'sign out failed';
    return 'ok';
    """
    let result = try? await view.callAsyncJavaScript(test,arguments:[:],in:nil,contentWorld:.page) as? String
    guard result == "ok" else { print("Cadence UI: \(result ?? "script failed")"); exit(1) }
    await checkSpeechTheme(view)
    await checkReload(view, app:.cadence)
    print("Cadence profile, TTS API, cancelled draft, authenticated request and sign-out verified")
    cadenceView = nil
    await checkSpool(sidebar)
    cadenceView = nil
    await checkPrism(sidebar)
}

@MainActor private func checkSpeechTheme(_ view: WKWebView) async {
    let test = """
    const button = document.querySelector('#theme');
    const background = () => getComputedStyle(document.documentElement).backgroundColor;
    const initial = background();
    button.click();
    const changed = background();
    button.click();
    return initial !== changed && initial === background();
    """
    guard (try? await view.callAsyncJavaScript(test,arguments:[:],in:nil,contentWorld:.page) as? Bool) == true else {
        print("Theme did not change"); exit(1)
    }
}

@MainActor private func checkSpool(_ sidebar: WKWebView) async {
    _ = try? await sidebar.evaluateJavaScript("document.querySelector('[data-app=\"tests2/spool\"]').click()")
    for _ in 0..<80 where cadenceView == nil { try? await Task.sleep(for:.milliseconds(50)) }
    guard let view = cadenceView else { print("Spool did not load"); exit(1) }
    await checkSpeechTheme(view)
    if ProcessInfo.processInfo.environment["TEST_LIVE_SPEECH"] == "1" {
        let probe = """
        const status = path => fetch('https://backend1.arfanc.com/'+path,{method:'POST'}).then(r=>r.status,()=>0);
        return [await status('stt'),await status('tts'),await status('sttOther'),await status('admin')];
        """
        let codes = try? await view.callAsyncJavaScript(probe,arguments:[:],in:nil,contentWorld:.page) as? [Int]
        guard codes == [401,0,0,0] else { print("Spool endpoint filter: \(codes ?? [])"); exit(1) }
    }
    (view.navigationDelegate as? Page)?.sessions.set(SpeechSession(token:"first",lifetime:60),for:.spool)
    let test = """
    const el = id => document.getElementById(id);
    const wait = () => new Promise(resolve => setTimeout(resolve,50));
    for(let i=0; i<100 && el('play').disabled; i++) await wait();
    if (el('native').hidden || window.Shoo || el('play').disabled) return 'sample or native link missing: '+el('status').textContent;
    const original = window.fetch;
    let valid = false;
    window.fetch = async (url, options) => {
        if (options.method === 'GET') return Response.json({transcripts:[],models:[{model:'@cf/openai/whisper-large-v3-turbo',configured:true,label:'Whisper'}]});
        const wav = new DataView(await options.body.arrayBuffer());
        valid = url === 'https://backend1.arfanc.com/stt' && options.headers.Authorization === 'Bearer fixture'
             && wav.getUint32(24,true) === 16000 && wav.getUint16(22,true) === 1 && wav.byteLength > 32000;
        return new Response(JSON.stringify({id:'abc',created:new Date().toISOString(),version:1,text:'Example sentence',language:'en',model:'mock'}));
    };
    window.dispatchEvent(new CustomEvent('spool-login',{detail:{token:'fixture'}}));
    for(let i=0; i<60 && el('submit').disabled; i++) await wait();
    el('submit').click();
    for(let i=0; i<60 && el('submit').disabled; i++) await wait();
    window.fetch = original;
    if (!valid || el('text').value !== 'Example sentence' || el('copy').disabled) return 'transcription failed: '+el('status').textContent;
    el('out').click();
    if (el('text').value || el('native').hidden || el('audio').hasAttribute('src')) return 'sign out failed';
    return 'ok';
    """
    let result = try? await view.callAsyncJavaScript(test,arguments:[:],in:nil,contentWorld:.page) as? String
    guard result == "ok" else { print("Spool UI: \(result ?? "script failed")"); exit(1) }
    await checkReload(view, app:.spool)
    print("Spool sample, mono WAV, transcription, sign-out and both theme switches verified")
}

@MainActor private func checkReload(_ view: WKWebView, app: SpeechApp) async {
    guard let page = view.navigationDelegate as? Page else { exit(1) }
    let scripts = view.configuration.userContentController
    let mock = """
    const realFetch = window.fetch;
    window.fetch = async (url,opts) => String(url).startsWith('https://backend1.arfanc.com/')
        ? Response.json({recordings:[],transcripts:[],images:[],models:[],configured:true,provider:'gemini',model:'mock-tts'})
        : realFetch(url,opts);
    """
    scripts.addUserScript(WKUserScript(source:mock,injectionTime:.atDocumentStart,forMainFrameOnly:true))
    func reload(signedIn: Bool) async {
        cadenceView = nil
        page.reload()
        for _ in 0..<100 where cadenceView == nil { try? await Task.sleep(for:.milliseconds(40)) }
        let restored = try? await view.evaluateJavaScript("!document.getElementById('account').hidden") as? Bool
        guard cadenceView === view, restored == signedIn else { print("\(app) reload: expected signedIn=\(signedIn), observed \(String(describing:restored)), cached=\(page.sessions.token(for:app) != nil)"); exit(1) }
    }
    // Wait until WebKit delivers the preceding sign-out navigation before a new login.
    for _ in 0..<40 where page.sessions.token(for:app) != nil { try? await Task.sleep(for:.milliseconds(25)) }
    guard page.sessions.token(for:app) == nil else { print("\(app) initial logout not delivered"); exit(1) }
    page.sessions.set(SpeechSession(token:"fixture",lifetime:60),for:app)
    await reload(signedIn:true)
    if app == .spool { await checkRecorder(view) }
    _ = try? await view.evaluateJavaScript("document.getElementById('out').click()")
    for _ in 0..<40 where page.sessions.token(for:app) != nil { try? await Task.sleep(for:.milliseconds(25)) }
    guard page.sessions.token(for:app) == nil else { print("\(app) sign-out did not clear session"); exit(1) }
    await reload(signedIn:false)
    scripts.removeAllUserScripts()
    print("\(app) reload restored the account and stayed signed out after logout")
}

// Test the real WebKit encoder and decoder with a generated tone, never the user's microphone.
@MainActor private func checkRecorder(_ view: WKWebView) async {
    let test = """
    const el = id => document.getElementById(id), pause = ms => new Promise(resolve => setTimeout(resolve,ms));
    for(let i=0;i<100 && el('record').disabled;i++) await pause(40);
    if (el('record').disabled) return 'record disabled';
    const devices = navigator.mediaDevices;
    Object.defineProperty(devices,'getUserMedia',{configurable:true,value:async()=>{throw new DOMException('Denied','NotAllowedError')}});
    el('record').click(); await pause(80);
    if (!el('status').textContent.includes('Privacy & Security')) return 'permission guidance missing';
    const ctx = new AudioContext(), source = ctx.createOscillator(), dest = ctx.createMediaStreamDestination();
    source.connect(dest); source.start(); ctx.resume();
    Object.defineProperty(devices,'getUserMedia',{configurable:true,value:async()=>dest.stream});
    try {
        el('record').click(); await pause(1100);
        if (!el('record').classList.contains('active')) return el('status').textContent;
        el('record').click();
        for(let i=0;i<80 && el('clip').textContent!=='Microphone recording';i++) await pause(50);
        if (el('clip').textContent!=='Microphone recording') return 'decode: '+el('status').textContent;
        if (el('submit').disabled || dest.stream.active || Number(el('seek').max)<0.2) return 'missing recording or microphone still active';
        return 'ok';
    } finally { delete devices.getUserMedia; source.stop(); ctx.close(); }
    """
    do {
        let result = try await view.callAsyncJavaScript(test,arguments:[:],in:nil,contentWorld:.page) as? String
        guard result == "ok" else { print("Spool recorder: \(result ?? "missing result")"); exit(1) }
        print("Spool permission guidance, WebKit recording, stop and local decode verified with a synthetic tone")
    } catch { print("Spool recorder test: \(error)"); exit(1) }
}

@MainActor private func checkPrism(_ sidebar: WKWebView) async {
    _ = try? await sidebar.evaluateJavaScript("document.querySelector('[data-app=\"tests2/prism\"]').click()")
    for _ in 0..<80 where cadenceView == nil { try? await Task.sleep(for:.milliseconds(50)) }
    guard let view = cadenceView else { print("Prism did not load"); exit(1) }
    await checkSpeechTheme(view)
    if ProcessInfo.processInfo.environment["TEST_LIVE_SPEECH"] == "1" {
        let probe = """
        const status = path => fetch('https://backend1.arfanc.com/'+path).then(r=>r.status,()=>0);
        return Promise.all(['images','images/fixture','images?after=test','imagesOther','tts','stt','admin'].map(status));
        """
        let codes = try? await view.callAsyncJavaScript(probe,arguments:[:],in:nil,contentWorld:.page) as? [Int]
        guard codes == [401,401,401,0,0,0,0] else { print("Prism endpoint filter: \(codes ?? [])"); exit(1) }
    }
    (view.navigationDelegate as? Page)?.sessions.set(SpeechSession(token:"first",lifetime:60),for:.prism)
    let test = """
    const el = id => document.getElementById(id);
    if (el('native').hidden || window.Shoo) return 'native link missing';
    const original = window.fetch, img = await (await fetch('poster.jpg')).blob();
    let images = [], posted = false;
    window.fetch = async (url, opts) => {
        if (!url.startsWith('https://backend1.arfanc.com/images') || opts.headers.Authorization !== 'Bearer fixture') throw Error();
        if (opts.method === 'POST') {
            const input = JSON.parse(opts.body);
            posted = input.model === 'mock' && !!input.prompt;
            images = [{...input, id:'sample', mime:'image/jpeg', size:img.size}];
            return Response.json(images[0]);
        }
        if (url.endsWith('/sample')) return new Response(img);
        return Response.json({images,models:[{model:'mock',configured:true,label:'Test'}]});
    };
    const wait = () => new Promise(r => setTimeout(r,40));
    window.dispatchEvent(new CustomEvent('prism-login',{detail:{token:'fixture'}}));
    for (let i=0;i<80 && el('fields').disabled;i++) await wait();
    el('sample').click(); el('submit').click();
    for (let i=0;i<80 && (el('fields').disabled || !el('preview').naturalWidth);i++) await wait();
    if (!posted || !el('preview').src.startsWith('blob:') || !el('preview').naturalWidth || !el('list').children.length) return 'generate: '+el('status').textContent;
    el('out').click(); window.fetch = original;
    if (el('list').children.length || el('prompt').value || !el('gallery').hidden) return 'stale data';
    return 'ok';
    """
    let result = try? await view.callAsyncJavaScript(test,arguments:[:],in:nil,contentWorld:.page) as? String
    guard result == "ok" else { print("Prism UI: \(result ?? "script failed")"); exit(1) }
    await checkReload(view, app:.prism)
    print("Prism login, image request, private preview, gallery, sign-out and theme verified")
}
