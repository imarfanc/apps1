import AppKit

/// A window size and place from a YAML file.
struct Preset: Encodable {
    enum Length: Encodable {
        case points(Double), percent(Double)
        func of(_ whole: Double) -> Double { switch self { case .points(let value): value; case .percent(let value): whole * value / 100 } }
        init?(_ text: String) {
            let percent = text.hasSuffix("%")
            guard let value = Double(percent ? String(text.dropLast()) : text), value.isFinite, value >= 0 else { return nil }
            self = percent ? .percent(value) : .points(value)
        }
    }
    enum Place: Encodable {
        case start, center, end, at(Length)
        func of(_ whole: Double, size: Double) -> Double {
            switch self { case .start: 0; case .center: (whole - size) / 2; case .end: whole - size; case .at(let length): length.of(whole) }
        }
    }
    enum Height: Encodable { case length(Length), aspect(Double) }
    struct ID: Equatable, Encodable { let file: String, line: Int }
    let id: ID
    var name: String, x: Place, y: Place, width: Length, height: Height

    /// `area` is the usable part of a screen, measured from its bottom left as AppKit does.
    func frame(in area: NSRect, minimum: NSSize) -> NSRect {
        let desiredWidth = min(area.width, max(minimum.width, width.of(area.width)))
        let size: NSSize
        switch height {
        case .length(let length):
            size = NSSize(width:desiredWidth.rounded(),
                          height:min(area.height, max(minimum.height, length.of(area.height))).rounded())
        case .aspect(let ratio):
            let fittedWidth = min(area.width, area.height * ratio,
                                  max(desiredWidth, minimum.height * ratio))
            size = NSSize(width:fittedWidth.rounded(), height:(fittedWidth / ratio).rounded())
        }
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

    private static var legacyName: String { "1-halves.yaml" }
    private static var layoutName: String { "1-layouts.yaml" }

    /// Seeds a new folder or adds the new layouts alongside an existing legacy file.
    static func prepare() throws {
        let files = FileManager.default
        guard let source = Bundle.main.url(forResource:"presets", withExtension:nil) else { return }
        if !files.fileExists(atPath:folder.path) {
            try files.createDirectory(at:ControlSocket.home, withIntermediateDirectories:true, attributes:[.posixPermissions:0o700])
            try files.copyItem(at:source, to:folder)
            return
        }
        let receipt = folder.appendingPathComponent(".layouts-added")
        guard files.fileExists(atPath:folder.appendingPathComponent(legacyName).path),
              !files.fileExists(atPath:receipt.path) else { return }
        let destination = folder.appendingPathComponent(layoutName)
        if !files.fileExists(atPath:destination.path) {
            try files.copyItem(at:source.appendingPathComponent(layoutName), to:destination)
        }
        try Data().write(to:receipt, options:.withoutOverwriting)
    }

    static func load() -> [Section] {
        let files = (try? FileManager.default.contentsOfDirectory(at:folder, includingPropertiesForKeys:nil)) ?? []
        let legacy = Bundle.main.url(forResource:"legacy-halves", withExtension:"yaml")
            .flatMap { try? Data(contentsOf:$0) }
        return files.filter { ["yaml","yml"].contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            .compactMap { file in
                // Keep the original copy available for editing, but hide the retired defaults.
                if file.lastPathComponent == legacyName, let legacy,
                   (try? Data(contentsOf:file)) == legacy { return nil }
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
            let heightText = item["height"]!
            let height: Preset.Height
            if let length = Preset.Length(heightText) {
                height = .length(length)
            } else {
                let parts = heightText.components(separatedBy:":")
                guard parts.count == 2, let wide = Double(parts[0]), let tall = Double(parts[1]),
                      wide.isFinite, tall.isFinite, wide > 0, tall > 0,
                      (wide / tall).isFinite, wide / tall > 0 else {
                    return fail("height of \(name) can't be \(heightText)")
                }
                height = .aspect(wide / tall)
            }
            section.presets.append(Preset(id:.init(file:file, line:itemLine), name:name, x:x, y:y, width:width, height:height))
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
