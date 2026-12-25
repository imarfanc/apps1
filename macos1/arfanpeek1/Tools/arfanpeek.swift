import Foundation

// arfanpeek: drives ArfanPeek1 from a terminal, a script or an AI agent, over Sources/ControlSocket.swift.

let help = """
arfanpeek drives ArfanPeek1: one window per page, made for pointing at elements.

Usage:
  arfanpeek open PAGE [--focus] [--size WxH] [--timeout S]
                                    Open a page in a new window, wait for it to load, print the window's id
  arfanpeek list [--json]           Windows: id, size, URL
  arfanpeek get SELECTOR [--up N] [--json]
  arfanpeek get --at X,Y [--up N] [--json]
                                    Identify one element: URL, selector, outer HTML, screenshot file and more
  arfanpeek pick [--copy|--preview] [--timeout S] [--json]
                                    Let the person at the Mac click an element, then print the same details
  arfanpeek mode [copy|preview]     Show or set what a pick does: copy at once, or preview first
  arfanpeek eval JS                 Run JavaScript in the page and print its value
  arfanpeek shot [FILE]             Save a PNG of what the window shows and print its path
  arfanpeek preset [NAME]           Move and resize the window with a preset, or list the presets
  arfanpeek layout inspect [--json]   Inspect preset order, window geometry and pick mode
  arfanpeek layout apply PLAN.json [--dry-run]
                                      Validate and apply changes against expectedRevision (use - for stdin)
  arfanpeek layout next [--window ID]  Cycle a window to its next preset
  arfanpeek reload [--hard]         Load the page again; --hard skips every cache
  arfanpeek focus | inspect | close

PAGE is a URL, localhost:8000, :8000, or an HTML file. The app is opened when it isn't running.
Every command on a page takes --window ID (-w ID). It is needed when several windows are open.
Layout commands require a running app and always return JSON. Layout apply accepts 1 to 128
changes with op "mode" and mode "copy" or "preview", or op "preset" with a window ID and
zero-based preset index from layout inspect. Use the inspection revision as expectedRevision.

  --at X,Y    CSS pixels from the page's top left corner on screen. A screenshot has 2 pixels for each on a Retina Mac.
  --up N      Go N parents up from the element.
  --timeout   Seconds: 30 for open and reload, 120 for pick.
  --focus     Bring the window to the front with the keyboard. Without it, open leaves your keyboard where it is.

A SELECTOR has to match exactly one element. " >>> " steps into a shadow root or a same-origin iframe:
  arfanpeek get 'my-card >>> button.primary'

eval takes an expression, or statements with return. await works. Click and type with it:
  arfanpeek eval 'document.querySelector("#save").click()'

Example:
  w=$(arfanpeek open :8000) && arfanpeek get '#save' -w "$w" --json | jq -r .screenshot

Exit status: 0 done, 1 refused or failed (the reason is printed), 2 a mistake in the command, 3 the app could not
be reached, 4 the time ran out.
"""

func warn(_ text: String) { FileHandle.standardError.write(Data("arfanpeek: \(text)\n".utf8)) }
func fail(_ text: String, _ status: Int32 = 2) -> Never {
    warn(text)
    if status == 2 { warn("run arfanpeek --help to see what it takes") }
    exit(status)
}
func say(_ text: String) { FileHandle.standardOutput.write(Data((text + "\n").utf8)) }
func json(_ value: Any) -> String {
    let data = try? JSONSerialization.data(withJSONObject:value, options:[.prettyPrinted,.sortedKeys,.withoutEscapingSlashes])
    return String(decoding:data ?? Data("null".utf8), as:UTF8.self)
}

func launch() {
    // This file is ArfanPeek1.app/Contents/MacOS/arfanpeek, often reached through a link.
    let app = URL(fileURLWithPath:Bundle.main.executablePath ?? "").resolvingSymlinksInPath()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    guard app.pathExtension == "app" else { fail("ArfanPeek1 is not running, and this command is not inside its app", 3) }
    let open = Process()
    open.executableURL = URL(fileURLWithPath:"/usr/bin/open")
    open.arguments = ["-g", app.path]
    if let home = ProcessInfo.processInfo.environment["ARFANPEEK_HOME"] { open.arguments = ["-g","-n","--env","ARFANPEEK_HOME=\(home)",app.path] }
    open.arguments! += ["--args","--background"]
    do { try open.run(); open.waitUntilExit() } catch { fail("could not open ArfanPeek1: \(error.localizedDescription)", 3) }
    guard open.terminationStatus == 0 else { fail("could not open ArfanPeek1", 3) }
    for _ in 0..<150 {
        if ControlSocket.send(Data(#"{"op":"ping"}"#.utf8), timeout:2)?.isEmpty == false { return }
        usleep(100_000)
    }
    fail("ArfanPeek1 opened but did not answer in 15 seconds", 3)
}
func ask(_ request: [String:Any], timeout: Double = 60, start: Bool = false) -> [String:Any] {
    let line = try! JSONSerialization.data(withJSONObject:request), seconds = Int(timeout.rounded(.up)) + 15
    var answer = ControlSocket.send(line, timeout:seconds)
    if answer == nil {
        guard start else { fail("ArfanPeek1 is not running. Use arfanpeek open PAGE", 3) }
        launch()
        answer = ControlSocket.send(line, timeout:seconds)
    }
    guard let answer, let reply = (try? JSONSerialization.jsonObject(with:answer)) as? [String:Any] else { fail("ArfanPeek1 did not answer", 3) }
    guard reply["ok"] as? Bool == true else { fail(reply["error"] as? String ?? "ArfanPeek1 refused that", 1) }
    return reply
}

@main enum ArfanPeek {
    static func main() {
        var words = Array(CommandLine.arguments.dropFirst())
        guard let command = words.first, !["help","--help","-h"].contains(command) else { say(help); exit(0) }
        words.removeFirst()
        if command == "layout" { runLayout(words); return }

        // Options each command takes; the ones in `valued` have a value after them.
        let valued: Set = ["--window","--size","--timeout","--at","--up"]
        let takes: [String:Set<String>] = [
            "open":["--focus","--size","--timeout"], "list":["--json"], "mode":[], "get":["--window","--at","--up","--json"],
            "pick":["--window","--copy","--preview","--timeout","--json"], "eval":["--window"], "shot":["--window"],
            "reload":["--window","--timeout","--hard"], "preset":["--window"], "focus":["--window"], "inspect":["--window"], "close":["--window"]]
        guard let allowed = takes[command] else { fail("\(command) is not a command arfanpeek knows") }
        var options: [String:String] = [:], plain: [String] = []
        while !words.isEmpty {
            var word = words.removeFirst()
            if word == "--" { plain += words; break }
            if word == "-w" { word = "--window" }
            guard word.hasPrefix("--") else { plain.append(word); continue }
            guard allowed.contains(word) else { fail("\(command) does not take \(word)") }
            if valued.contains(word) {
                guard !words.isEmpty else { fail("\(word) needs a value after it") }
                options[word] = words.removeFirst()
            } else { options[word] = "" }
        }
        let most = ["open","get","eval","shot","mode","preset"].contains(command) ? 1 : 0
        if plain.count > most { fail("\(command) does not know what to do with \(plain[most]). Quote text with spaces") }

        func pair(_ option: String, _ separator: Character) -> (Double, Double)? {
            guard let text = options[option] else { return nil }
            let parts = text.split(separator:separator).compactMap { Double($0) }
            guard parts.count == 2, parts.allSatisfy({ $0.isFinite && $0 >= 0 }) else { fail("\(option) takes two numbers, not \(text)") }
            return (parts[0], parts[1])
        }
        var request: [String:Any] = ["op":command]
        request["window"] = options["--window"]
        var timeout = command == "pick" ? 120.0 : 30
        if let given = options["--timeout"] {
            guard let seconds = Double(given), seconds > 0, seconds <= 86400 else { fail("--timeout takes a number of seconds, not \(given)") }
            timeout = seconds
        }
        request["timeout"] = timeout
        let wantsJSON = options["--json"] != nil

        switch command {
        case "open":
            guard let page = plain.first else { fail("open needs a page") }
            do { request["url"] = try PageURL.parse(page, in:FileManager.default.currentDirectoryPath).absoluteString } catch { fail(error.localizedDescription, 1) }
            if let (width, height) = pair("--size", "x") {
                guard width >= 200, height >= 150, width <= 10000, height <= 10000 else { fail("--size goes from 200x150 to 10000x10000") }
                request["width"] = width; request["height"] = height
            }
            request["focus"] = options["--focus"] != nil
            let window = ask(request, timeout:timeout, start:true)["window"] as? [String:Any] ?? [:]
            say(window["id"] as? String ?? "")
            finishLoad(window)
        case "preset":
            request["name"] = plain.first
            let answer = ask(request, start:plain.isEmpty)
            for name in answer["presets"] as? [String] ?? [] { say(name) }
            for problem in answer["problems"] as? [String] ?? [] { warn(problem) }
        case "reload":
            request["hard"] = options["--hard"] != nil
            finishLoad(ask(request, timeout:timeout)["window"] as? [String:Any] ?? [:])
        case "list":
            let windows = ask(request)["windows"] as? [[String:Any]] ?? []
            if wantsJSON { say(json(windows)); return }
            for window in windows {
                let note = (window["error"] as? String).map { "  (\($0))" } ?? ""
                say("\(window["id"] ?? "")  \(window["width"] ?? "")x\(window["height"] ?? "")  \(window["url"] ?? "")\(note)")
            }
        case "mode":
            if let mode = plain.first {
                guard ["copy","preview"].contains(mode) else { fail("mode is copy or preview, not \(mode)") }
                request["mode"] = mode
            }
            say(ask(request, start:true)["mode"] as? String ?? "")
        case "get", "pick":
            if command == "get" {
                if let (x, y) = pair("--at", ",") { request["x"] = x; request["y"] = y }
                request["selector"] = plain.first
                guard (options["--at"] == nil) != (plain.first == nil) else { fail("get needs a selector or --at X,Y") }
                if let given = options["--up"] {
                    guard let up = Int(given), up >= 0 else { fail("--up takes a number of parents, not \(given)") }
                    request["up"] = up
                }
            }
            if options["--copy"] != nil && options["--preview"] != nil { fail("give --copy or --preview, not both") }
            if options["--copy"] != nil { request["preview"] = false }
            if options["--preview"] != nil { request["preview"] = true }
            let answer = ask(request, timeout:timeout)
            if answer["timedOut"] as? Bool == true { fail("nothing was picked in \(Int(timeout)) seconds", 4) }
            say(wantsJSON ? json(answer["element"] ?? [:]) : answer["summary"] as? String ?? "")
        case "eval":
            guard let script = plain.first else { fail("eval needs some JavaScript") }
            request["script"] = script
            let value = ask(request, timeout:3600)["value"] as? String ?? "null"
            // Plain text prints without quotes; everything else as JSON.
            say((try? JSONDecoder().decode(String.self, from:Data(value.utf8))) ?? value)
        case "shot":
            let path = ask(request)["path"] as? String ?? ""
            guard let file = plain.first else { say(path); return }
            let target = URL(fileURLWithPath:(file as NSString).expandingTildeInPath)
            do { try Data(contentsOf:URL(fileURLWithPath:path)).write(to:target) } catch { fail(error.localizedDescription, 1) }
            say(target.path)
        default: _ = ask(request)
        }
    }
    static func runLayout(_ words: [String]) {
        func reject(_ code: String, _ message: String, _ status: Int32) -> Never {
            say(json(["ok":false, "code":code, "error":message]))
            exit(status)
        }
        var request: [String:Any]
        switch words.first {
        case "inspect" where words == ["inspect"] || words == ["inspect","--json"]:
            request = ["op":"layout-inspect"]
        case "apply" where words.count == 2 || (words.count == 3 && words[2] == "--dry-run"):
            let input = words[1] == "-" ? FileHandle.standardInput : FileHandle(forReadingAtPath:words[1])
            guard let input else { reject("input", "Cannot open plan.", 2) }
            let limit = 128 * 1024
            var data = Data()
            do {
                while let chunk = try input.read(upToCount:16 * 1024), !chunk.isEmpty {
                    data.append(chunk)
                    guard data.count <= limit else { reject("input", "Plan exceeds 128 KiB.", 2) }
                }
            } catch { reject("input", "Cannot read plan.", 2) }
            guard let plan = (try? JSONSerialization.jsonObject(with:data)) as? [String:Any] else {
                reject("input", "Plan must be a JSON object.", 2)
            }
            request = ["op":"layout-apply", "plan":plan, "dryRun":words.count == 3]
        case "next" where words.count == 1 || (words.count == 3 && ["--window","-w"].contains(words[1])):
            request = ["op":"layout-next"]
            if words.count == 3 { request["window"] = words[2] }
        default:
            reject("usage", "Use layout inspect, layout apply PLAN.json [--dry-run], or layout next [--window ID].", 2)
        }
        guard let line = try? JSONSerialization.data(withJSONObject:request),
              let reply = ControlSocket.send(line, timeout:15),
              let result = (try? JSONSerialization.jsonObject(with:reply)) as? [String:Any],
              let ok = result["ok"] as? Bool else {
            reject("unavailable", "A running ArfanPeek1 with layout control is required.", 3)
        }
        if !ok, result["code"] == nil {
            reject("unavailable", "A running ArfanPeek1 with layout control is required.", 3)
        }
        say(json(result))
        if !ok { exit(1) }
    }
    static func finishLoad(_ window: [String:Any]) {
        if let error = window["error"] as? String { fail("the page did not load: \(error)", 1) }
        if window["timedOut"] as? Bool == true { fail("the page is still loading", 4) }
        if let status = window["status"] as? Int, status >= 400 { warn("the server answered HTTP \(status)") }
    }
}
