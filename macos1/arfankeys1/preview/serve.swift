import Darwin
import Foundation
import Network

let name = "ArfanKeys1 preview"
let environment = ProcessInfo.processInfo.environment
func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

guard CommandLine.arguments.count == 2 else { fail("Start the preview with ./preview/preview.sh") }
let root = URL(fileURLWithPath:CommandLine.arguments[1], isDirectory:true)
guard FileManager.default.fileExists(atPath:root.appendingPathComponent("index.html").path) else {
    fail("Preview folder is missing index.html. Run ./preview/preview.sh again.")
}
let portText = environment["PORT"] ?? ""
guard let number = UInt16(portText.isEmpty ? "8058" : portText), number > 0,
      let port = NWEndpoint.Port(rawValue:number) else { fail("PORT must be a number from 1 to 65535.") }
let url = URL(string:"http://127.0.0.1:\(number)/")!

// The launcher stages symlinks to the editable UI files. Never serve directory listings.
struct Site: Sendable {
    let root: URL
    private static let types = ["html":"text/html; charset=utf-8", "css":"text/css; charset=utf-8",
                                "mjs":"text/javascript", "js":"text/javascript; charset=utf-8", "json":"application/json", "txt":"text/plain; charset=utf-8", "png":"image/png"]

    func accept(_ connection: NWConnection) {
        let queue = DispatchQueue.global(qos:.userInitiated)
        connection.start(queue:queue)
        queue.asyncAfter(deadline:.now() + 10) { [weak connection] in connection?.cancel() }
        receive(connection, Data())
    }

    private func receive(_ connection: NWConnection, _ previous: Data) {
        connection.receive(minimumIncompleteLength:1, maximumLength:16384 - previous.count) { data, _, done, error in
            guard let data, !data.isEmpty, error == nil else { connection.cancel(); return }
            let request = previous + data
            if request.range(of:Data("\r\n\r\n".utf8)) != nil {
                let line = String(decoding:request.prefix { $0 != 13 }, as:UTF8.self)
                respond(connection, line)
            } else if done || request.count >= 16384 {
                connection.cancel()
            } else {
                receive(connection, request)
            }
        }
    }

    private func respond(_ connection: NWConnection, _ line: String) {
        let fields = line.split(separator:" ")
        let head = fields.first == "HEAD"
        func send(_ status: String, type: String = "text/plain", body: Data = Data()) {
            let headers = ["HTTP/1.1 \(status)", "X-Preview: \(name)", "Content-Type: \(type)",
                           "Content-Length: \(body.count)", "Cache-Control: no-store", "Connection: close",
                           "X-Content-Type-Options: nosniff", "", ""].joined(separator:"\r\n")
            var response = Data(headers.utf8)
            if !head { response.append(body) }
            connection.send(content:response, completion:.contentProcessed { _ in connection.cancel() })
        }
        guard fields.count == 3 else { return send("400 Bad Request") }
        guard head || fields[0] == "GET" else { return send("405 Method Not Allowed") }
        let target = fields[1].prefix { $0 != "?" }
        guard let path = String(target).removingPercentEncoding, path.hasPrefix("/"),
              !path.contains("\0"), !path.contains("\\"),
              !path.split(separator:"/").contains(where: { $0.hasPrefix(".") }) else { return send("400 Bad Request") }
        let file = root.appendingPathComponent(path == "/" ? "index.html" : String(path.dropFirst()))
        guard let type = Self.types[file.pathExtension.lowercased()],
              let data = try? Data(contentsOf:file) else { return send("404 Not Found") }
        send("200 OK",type:type,body:data)
    }
}

func paint(_ text: String, _ color: String) -> String {
    guard isatty(STDOUT_FILENO) == 1, environment["NO_COLOR"] == nil, environment["TERM"] != "dumb" else { return text }
    return "\u{1b}[\(color)m\(text)\u{1b}[0m"
}

func banner(already: Bool = false) {
    var size = winsize()
    _ = ioctl(STDOUT_FILENO, TIOCGWINSZ, &size)
    let width = size.ws_col > 0 ? Int(size.ws_col) : 80
    let state = already ? "● Already running" : "● Running"
    let gap = name.count + state.count + 6 <= width ? "    " : "\n  "
    print("\n  " + paint(name,"1") + gap + paint(state,"1;32"))
    print("  " + paint(url.absoluteString,"1;36"))
    if already {
        print("  Use the existing preview. No second server started.")
    } else if isatty(STDIN_FILENO) == 1 {
        var line = ""
        for item in ["[b] Chrome", "[a] Ardia", "[c] Copy link", "[x] Stop"] {
            if !line.isEmpty && line.count + item.count + 5 > width { print("  " + line); line = "" }
            line += line.isEmpty ? item : "   " + item
        }
        print("  " + line)
    } else { print("  Ctrl-C to stop") }
    print()
}

func shortcut(_ key: String) {
    let process = Process()
    let app = key == "a" ? "Ardia" : "Google Chrome"
    let copy = key == "c"
    process.executableURL = URL(fileURLWithPath:copy ? "/usr/bin/pbcopy" : "/usr/bin/open")
    let pipe = Pipe()
    if copy { process.standardInput = pipe }
    else { process.arguments = ["-a", app, url.absoluteString] }
    process.standardError = FileHandle.nullDevice
    do {
        try process.run()
        if copy {
            pipe.fileHandleForWriting.write(Data(url.absoluteString.utf8))
            pipe.fileHandleForWriting.closeFile()
        }
        process.waitUntilExit()
        if process.terminationStatus == 0 {
            print(copy ? "  ✓ Link copied" : "  ✓ Opened in \(app)")
            return
        }
    } catch {}
    print(copy ? "  Could not copy link." : "  Could not open \(app).")
}

// Keep terminal state and shutdown on the main queue. HTTP connections run independently.
var original: termios?
var keyboard: DispatchSourceRead?
var signals = [DispatchSourceSignal]()
@MainActor func stop() -> Never {
    if var saved = original { tcsetattr(STDIN_FILENO,TCSADRAIN,&saved) }
    print("\n  ○ \(name) stopped")
    exit(0)
}

@MainActor func startKeyboard() {
    guard isatty(STDIN_FILENO) == 1 else { return }
    var mode = termios()
    guard tcgetattr(STDIN_FILENO,&mode) == 0 else { fail("Cannot read terminal settings.") }
    original = mode
    mode.c_lflag &= ~tcflag_t(ICANON | ECHO)
    withUnsafeMutableBytes(of:&mode.c_cc) { chars in
        chars[Int(VMIN)] = 1
        chars[Int(VTIME)] = 0
    }
    guard tcsetattr(STDIN_FILENO,TCSANOW,&mode) == 0 else { fail("Cannot set terminal mode.") }
    let input = DispatchSource.makeReadSource(fileDescriptor:STDIN_FILENO,queue:.main)
    input.setEventHandler {
        var byte: UInt8 = 0
        guard read(STDIN_FILENO,&byte,1) == 1 else { stop() }
        let key = String(UnicodeScalar(byte)).lowercased()
        if key == "x" { stop() }
        if ["a","b","c"].contains(key) { shortcut(key) }
    }
    keyboard = input
    input.resume()
}

final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

func checkExisting() async -> Never {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.connectionProxyDictionary = [:]
    configuration.timeoutIntervalForResource = 2
    let session = URLSession(configuration:configuration,delegate:NoRedirect(),delegateQueue:nil)
    var request = URLRequest(url:url)
    request.httpMethod = "HEAD"
    if let (_, response) = try? await session.data(for:request), let http = response as? HTTPURLResponse,
       http.statusCode == 200, http.value(forHTTPHeaderField:"X-Preview") == name {
        banner(already:true)
        exit(0)
    }
    fail("Port \(number) is in use by another app. Try: PORT=\(number == 8058 ? 8058 : 8058) ./preview/preview.sh (from the project directory)")
}

setbuf(stdout,nil)
for code in [SIGINT,SIGTERM,SIGHUP] {
    signal(code,SIG_IGN)
    let source = DispatchSource.makeSignalSource(signal:code,queue:.main)
    source.setEventHandler { stop() }
    source.resume()
    signals.append(source)
}
let parameters = NWParameters.tcp
parameters.requiredLocalEndpoint = .hostPort(host:.ipv4(.loopback),port:port)
let listener: NWListener
do { listener = try NWListener(using:parameters) }
catch { fail("Cannot create preview server: \(error.localizedDescription)") }
let site = Site(root:root)
listener.newConnectionHandler = { connection in site.accept(connection) }
@MainActor @Sendable func update(_ state: NWListener.State) async {
    switch state {
    case .ready: startKeyboard(); banner()
    case .failed(.posix(.EADDRINUSE)), .waiting(.posix(.EADDRINUSE)): await checkExisting()
    case .failed(let error), .waiting(let error): fail("Could not start preview: \(error)")
    default: break
    }
}
listener.stateUpdateHandler = { state in Task { await update(state) } }
listener.start(queue:.main)
RunLoop.main.run()
