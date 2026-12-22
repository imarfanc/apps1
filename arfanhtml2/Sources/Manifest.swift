import Foundation

/// Only the schema-2 fields used by the viewer, not a general YAML decoder.
struct Manifest {
    private var values = [String:String]()
    private(set) var links = [(label:String, path:String)]()
    subscript(_ key: String) -> String? { values[key] }

    init(_ url: URL) throws {
        let data = try Library.read(url, limit:65536)
        guard let text = String(data:data,encoding:.utf8) else { throw Problem("Expected UTF-8 metadata.") }
        let wanted: Set<String> = ["schema_version", "library.name", "group.name", "app.name",
            "app.description", "appearance.favicon", "catalog.tags", "runtime.entry_point", "runtime.runs"]
        var section = "", childIndent: Int?, readingLinks = false, label: String?
        for line in text.components(separatedBy:.newlines) {
            let trimmed = line.trimmingCharacters(in:.whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") { continue }
            let indent = line.prefix(while: { $0.isWhitespace }).count
            if indent == 0 { section = ""; childIndent = nil }
            guard let colon = trimmed.firstIndex(of: ":") else { continue }
            let key = trimmed[..<colon].trimmingCharacters(in:.whitespaces)
            let raw = trimmed[trimmed.index(after:colon)...].trimmingCharacters(in:.whitespaces)
            if indent == 0 && (raw.isEmpty || raw.hasPrefix("#")) { section = key; continue }
            if indent > 0 {
                guard !section.isEmpty else { continue }
                if childIndent == nil { childIndent = indent }
                if indent != childIndent {
                    if readingLinks && key == "- label" { label = try Self.scalar(raw) }
                    if readingLinks && key == "path", let name = label {
                        links.append((name,try Self.scalar(raw))); label = nil
                    }
                    continue
                }
            }
            let field = indent == 0 ? key : section + "." + key
            readingLinks = field == "runtime.secondary_links"
            guard wanted.contains(field) else { continue }
            let value = try Self.scalar(raw)
            guard values.updateValue(value, forKey:field) == nil else { throw Problem("Duplicate manifest field: \(field)") }
        }
        guard values["schema_version"] == "2" else { throw Problem("Expected schema_version: 2.") }
    }

    var tags: [String] {
        guard let tags = values["catalog.tags"], tags.first == "[", tags.last == "]" else { return [] }
        return tags.dropFirst().dropLast().split(separator:",").compactMap {
            try? Self.scalar($0.trimmingCharacters(in:.whitespaces))
        }
    }

    private static func scalar(_ text: String) throws -> String {
        guard let quote = text.first, quote == "\"" || quote == "'" else {
            return String(text.prefix { $0 != "\t" }).components(separatedBy:" #")[0].trimmingCharacters(in:.whitespaces)
        }
        var rest = text.dropFirst(), value = ""
        while let char = rest.popFirst() {
            if char == quote {
                if quote == "'", rest.first == quote { rest.removeFirst(); value.append(quote); continue }
                let tail = rest.trimmingCharacters(in:.whitespaces)
                if tail.isEmpty || tail.hasPrefix("#") { return value }
                break
            }
            if quote == "\"", char == "\\" {
                guard let escaped = rest.popFirst(), escaped == quote || escaped == "\\" else { break }
                value.append(escaped)
            } else { value.append(char) }
        }
        throw Problem("Invalid quoted manifest value.")
    }
}
