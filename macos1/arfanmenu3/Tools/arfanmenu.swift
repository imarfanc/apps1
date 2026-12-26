import Foundation
import Darwin

@main
enum ArfanMenuCLI {
    static let usage = """
    arfanmenu launcher inspect --json
    arfanmenu launcher apply PLAN.json [--dry-run]   (use - for stdin)
    arfanmenu launcher pin|unpin|hide|unhide|unassign APP_ID
    arfanmenu launcher move APP_ID INDEX   (zero-based)
    arfanmenu launcher assign APP_ID CATEGORY_ID
    arfanmenu launcher sort
    arfanmenu settings open [app-palette|app-switcher|quick-panel|screenshots|clipboard]
    arfanmenu palette inspect
    arfanmenu palette enable|disable BUNDLE_ID
    arfanmenu palette add-action BUNDLE_ID TITLE SF_SYMBOL CHORD   (e.g. cmd+shift+p)
    arfanmenu palette add-divider|add-spacer BUNDLE_ID
    arfanmenu palette remove BUNDLE_ID ITEM_ID   (see inspect → apps[].items)
    arfanmenu clipboard inspect|list
    arfanmenu clipboard get|copy|pin|unpin|trash|restore UUID   (get prints content)
    arfanmenu screenshots inspect
    arfanmenu screenshots take --interactive
    arfanmenu screenshots reveal last|folder
    Requires a running ArfanMenu3. All results are JSON; --json is optional for reads.
    """

    static func request(_ args: [String]) throws -> LauncherRequest {
        if args == ["launcher", "inspect", "--json"] || args == ["launcher", "inspect"] {
            return LauncherRequest(version: 1, command: .inspect, plan: nil)
        }
        if args.count >= 2, let command = LauncherRequest.Command(rawValue: args[0] + " " + args[1]) {
            var values = Array(args.dropFirst(2))
            if command == .openSettings && values.isEmpty { values = ["settings"] }
            if [.palette, .clipboard, .list, .get, .screenshots].contains(command), values.last == "--json" { values.removeLast() }
            let request = LauncherRequest(version: 1, command: command, plan: nil, arguments: values)
            do { try request.validate() } catch { throw ControlError("usage", usage) }
            return request
        }
        guard args.count == 3 || (args.count == 4 && args[3] == "--dry-run"),
              args.prefix(2) == ["launcher", "apply"] else { throw ControlError("usage", usage) }
        let input = args[2] == "-" ? FileHandle.standardInput : FileHandle(forReadingAtPath: args[2])
        guard let input else { throw ControlError("input", "Cannot open plan.") }
        var data = Data()
        while let chunk = try input.read(upToCount: 16384), !chunk.isEmpty {
            data.append(chunk)
            guard data.count <= LauncherSocket.maximumPlan else { throw ControlError("input", "Plan exceeds 1 MiB.") }
        }
        return LauncherRequest(version: 1, command: args.count == 4 ? .preview : .apply, plan: data)
    }

    static func run(_ request: LauncherRequest) throws -> Data {
        try LauncherSocket.checkDirectory()
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw LauncherSocket.ioError }
        defer { close(fd) }
        try LauncherSocket.configure(fd)
        guard try LauncherSocket.address({ connect(fd, $0, $1) }) == 0 else {
            throw ControlError("unavailable", "Start a version of ArfanMenu3 with launcher control.")
        }
        try LauncherSocket.verifyPeer(fd)
        try LauncherSocket.write(JSONEncoder().encode(request), to: fd)
        let result = try LauncherSocket.receive(fd, limit: LauncherSocket.maximumResponse)
        if let error = try? JSONDecoder().decode(ControlError.self, from: result) { throw error }
        guard let object = try? JSONSerialization.jsonObject(with: result) as? [String: Any],
              object["revision"] is String || object["command"] as? String == request.command.rawValue else { throw LauncherSocket.ioError }
        return result
    }

    static func main() {
        let args = Array(CommandLine.arguments.dropFirst())
        if args == ["--help"] { print(usage); return }
        do {
            print(String(decoding: try run(request(args)), as: UTF8.self))
        } catch {
            FileHandle.standardError.write(ControlError.response(error) + Data([10]))
            exit(1)
        }
    }
}
