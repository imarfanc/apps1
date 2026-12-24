import AppKit

/// A window size and place from a YAML file.
struct Preset {
    enum Length {
        case points(Double), percent(Double)
        func of(_ whole: Double) -> Double { switch self { case .points(let value): value; case .percent(let value): whole * value / 100 } }
        init?(_ text: String) {
            let percent = text.hasSuffix("%")
            guard let value = Double(percent ? String(text.dropLast()) : text), value.isFinite, value >= 0 else { return nil }
            self = percent ? .percent(value) : .points(value)
        }
    }
    enum Place {
        case start, center, end, at(Length)
        func of(_ whole: Double, size: Double) -> Double {
            switch self { case .start: 0; case .center: (whole - size) / 2; case .end: whole - size; case .at(let length): length.of(whole) }
        }
    }
    var name: String, x: Place, y: Place, width: Length, height: Length

    /// `area` is the usable part of a screen, measured from its bottom left as AppKit does.
    func frame(in area: NSRect, minimum: NSSize) -> NSRect {
        let size = NSSize(width:min(area.width, max(minimum.width, width.of(area.width))).rounded(),
                          height:min(area.height, max(minimum.height, height.of(area.height))).rounded())
        // Keep all of it on the screen.
        let left = min(max(0, x.of(area.width, size:size.width)), area.width - size.width)
        let top = min(max(0, y.of(area.height, size:size.height)), area.height - size.height)
        return NSRect(x:(area.minX + left).rounded(), y:(area.maxY - top - size.height).rounded(), width:size.width, height:size.height)
    }
}

/// Reads the preset files. Only the YAML they use is understood: a `presets:` list of `key: value` items.
/// A preset with a mistake is left out and explained; the others still work.
enum PresetFiles {
    struct Section { var presets: [Preset] = [], problems: [String] = [] }
    static var folder: URL { ControlSocket.home.appendingPathComponent("presets") }

    /// Puts the app's own presets in the folder when there is none yet.
    static func prepare() throws {
        guard !FileManager.default.fileExists(atPath:folder.path), let source = Bundle.main.url(forResource:"presets", withExtension:nil) else { return }
        try FileManager.default.createDirectory(at:ControlSocket.home, withIntermediateDirectories:true, attributes:[.posixPermissions:0o700])
        try FileManager.default.copyItem(at:source, to:folder)
    }
    static func load() -> [Section] {
        let files = (try? FileManager.default.contentsOfDirectory(at:folder, includingPropertiesForKeys:nil)) ?? []
        return files.filter { ["yaml","yml"].contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            .map { file in
                guard let text = try? String(contentsOf:file, encoding:.utf8) else { return Section(problems:["\(file.lastPathComponent) can't be read"]) }
                return parse(text, file:file.lastPathComponent)
            }
    }

    static func parse(_ text: String, file: String) -> Section {
        var section = Section(), item: [String:String]?, itemLine = 0, broken = false, listed = false
        func problem(_ line: Int, _ what: String) { section.problems.append("\(file) line \(line): \(what)") }
        func finish() {
            defer { item = nil; broken = false }
            guard let item, !broken else { return }
            func fail(_ what: String) { problem(itemLine, what) }
            guard let name = item["name"], !name.isEmpty else { return fail("the preset has no name") }
            for key in ["x","y","width","height"] where item[key] == nil { return fail("\(name) has no \(key)") }
            func place(_ key: String, _ first: String, _ last: String) -> Preset.Place? {
                switch item[key]! { case first: .start; case "center": .center; case last: .end; case let text: Preset.Length(text).map { .at($0) } }
            }
            guard let x = place("x", "left", "right") else { return fail("x of \(name) can't be \(item["x"]!)") }
            guard let y = place("y", "top", "bottom") else { return fail("y of \(name) can't be \(item["y"]!)") }
            guard let width = Preset.Length(item["width"]!) else { return fail("width of \(name) can't be \(item["width"]!)") }
            guard let height = Preset.Length(item["height"]!) else { return fail("height of \(name) can't be \(item["height"]!)") }
            section.presets.append(Preset(name:name, x:x, y:y, width:width, height:height))
        }
        for (index, raw) in text.components(separatedBy:.newlines).enumerated() {
            var line = raw.trimmingCharacters(in:.whitespaces)
            if line.isEmpty || line.hasPrefix("#") || line == "---" { continue }
            if line.range(of:#"^presets:\s*(#.*)?$"#, options:.regularExpression) != nil { listed = true; continue }
            guard listed else { problem(index + 1, "expected presets:"); return section }
            if line == "-" || line.hasPrefix("- ") {
                finish()
                item = [:]; itemLine = index + 1
                line = line.dropFirst().trimmingCharacters(in:.whitespaces)
                if line.isEmpty || line.hasPrefix("#") { continue }
            }
            guard item != nil, let colon = line.firstIndex(of:":") else { problem(index + 1, "expected name: value"); broken = true; continue }
            let key = line[..<colon].trimmingCharacters(in:.whitespaces)
            guard ["name","x","y","width","height"].contains(key) else { problem(index + 1, "\(key) is not a preset value"); broken = true; continue }
            item![key] = value(line[line.index(after:colon)...].trimmingCharacters(in:.whitespaces))
        }
        finish()
        return section
    }
    /// Without quotes, or without the note after it.
    private static func value(_ text: String) -> String {
        if let quote = text.first, "\"'".contains(quote), let end = text.dropFirst().firstIndex(of:quote) {
            return String(text[text.index(after:text.startIndex)..<end])
        }
        return (text.range(of:#"(^|\s)#"#, options:.regularExpression).map { String(text[..<$0.lowerBound]) } ?? text).trimmingCharacters(in:.whitespaces)
    }
}
