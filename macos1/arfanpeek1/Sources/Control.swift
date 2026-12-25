import AppKit

/// What the arfanpeek command can ask for. Tools/arfanpeek.swift is the other end.
extension Application {
    struct Request: Decodable {
        var op: String
        var window, url, selector, script, mode, name: String?
        var focus, preview, hard: Bool?
        var x, y, width, height, timeout: Double?
        var up: Int?
    }

    func answer(_ line: Data) async -> Data {
        if let request = (try? JSONSerialization.jsonObject(with:line)) as? [String:Any],
           let op = request["op"] as? String, ["layout-inspect","layout-apply","layout-next"].contains(op) {
            return layoutAnswer(op, request:request)
        }
        var reply: [String:Any]
        do {
            reply = try await perform(try JSONDecoder().decode(Request.self, from:line))
            reply["ok"] = true
        } catch { reply = ["ok":false, "error":error.localizedDescription] }
        return (try? JSONSerialization.data(withJSONObject:reply, options:.withoutEscapingSlashes)) ?? Data(#"{"ok":false,"error":"The answer could not be written."}"#.utf8)
    }

    private func page(_ request: Request) throws -> Page {
        if let id = request.window {
            guard let page = pages.first(where:{ $0.id == id }) else { throw Problem("There is no window \(id).") }
            return page
        }
        guard let first = pages.first else { throw Problem("No page is open. Use arfanpeek open PAGE.") }
        guard pages.count == 1 else { throw Problem("Several windows are open. Add --window with one of: \(pages.map { "\($0.id) (\($0.url))" }.joined(separator:", ")).") }
        return first
    }
    private func element(_ element: Element) throws -> [String:Any] {
        let object = try JSONSerialization.jsonObject(with:JSONEncoder().encode(element))
        return ["element":object, "summary":element.summary]
    }
    private func loaded(_ page: Page, _ request: Request) async -> [String:Any] {
        let done = await page.settled(request.timeout ?? 30)
        return state(page).merging(["timedOut":!done]) { $1 }
    }
    private func state(_ page: Page) -> [String:Any] {
        var state: [String:Any] = ["id":page.id, "url":page.url, "title":page.web.title ?? "", "loading":page.loading, "picking":page.pick != nil,
                                   "width":Int(page.web.bounds.width), "height":Int(page.web.bounds.height), "focused":page.window.isKeyWindow]
        state["status"] = page.status
        state["error"] = page.failure
        return state
    }

    private func perform(_ request: Request) async throws -> [String:Any] {
        switch request.op {
        case "ping": return ["version":version]
        case "list": return ["windows":pages.map(state)]
        case "mode":
            if let mode = request.mode { previewFirst = mode == "preview" }
            return ["mode":previewFirst ? "preview" : "copy"]
        case "preset" where request.name == nil:
            let sections = PresetFiles.load()
            return ["presets":sections.flatMap(\.presets).map(\.name), "problems":sections.flatMap(\.problems)]
        case "open":
            guard let url = request.url.flatMap(URL.init(string:)) else { throw Problem("Give a page to open.") }
            var size: NSSize?
            if let width = request.width, let height = request.height { size = NSSize(width:width,height:height) }
            let page = open(URLRequest(url:url), focus:request.focus ?? false, size:size)
            return ["window":await loaded(page, request)]
        default: break
        }
        let page = try page(request)
        switch request.op {
        case "get":
            var how: [String:Any] = ["up":request.up ?? 0]
            if let selector = request.selector { how["selector"] = selector }
            else if let x = request.x, let y = request.y { how["x"] = x; how["y"] = y }
            else { throw Problem("Give a selector or --at X,Y.") }
            return try element(try await page.describe(how))
        case "pick":
            show(page)
            guard let pick = page.startPick(preview:request.preview) else { throw Problem("The page did not load, so there is nothing to pick.") }
            let end = Date().addingTimeInterval(request.timeout ?? 120)
            while pick.outcome == nil, Date() < end { try await Task.sleep(for:.milliseconds(50)) }
            switch pick.outcome {
            case .copied(let picked): return try element(picked)
            case .cancelled: throw Problem("The pick was cancelled.")
            case nil:
                if page.pick === pick { page.finish(.cancelled) }
                return ["timedOut":true]
            }
        case "eval":
            guard let script = request.script else { throw Problem("Give some JavaScript.") }
            return ["value":try await page.evaluate(script)]
        case "shot":
            if let failure = page.failure { throw Problem("The page did not load: \(failure)") }
            return ["path":try await Shots.take(page.web, "page")]
        case "reload":
            page.reload(hard:request.hard ?? false)
            return ["window":await loaded(page, request)]
        case "preset":
            let presets = PresetFiles.load().flatMap(\.presets)
            guard let preset = presets.first(where:{ $0.name.lowercased() == request.name?.lowercased() }) else {
                throw Problem("There is no preset \(request.name ?? ""). There is: \(presets.map(\.name).joined(separator:"; ")).")
            }
            apply(preset, to:page)
        case "focus": show(page)
        case "inspect": try page.inspect()
        case "close": page.window.close()
        default: throw Problem("ArfanPeek1 \(version) does not know \(request.op).")
        }
        return [:]
    }
}
