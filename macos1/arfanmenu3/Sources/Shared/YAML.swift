import Foundation

/// The YAML ArfanMenu3 reads and writes: App Palette presets and settings
/// files. Block mappings and sequences, flow `[…]` and `{…}`, plain, single-
/// and double-quoted scalars, and `#` comments. Values come back in the shapes
/// `JSONSerialization` gives (`[String: Any]`, `[Any]`, `String`, `NSNumber`,
/// `NSNull`), so a YAML file and a JSON file go through the same checks.
///
/// Anchors, aliases, tags, block scalars (`|`, `>`), multi-line plain scalars
/// and multiple documents are refused with the line they are on, rather than
/// half-read. `string(from:)` writes only what `parse` reads back.
enum YAML {
    struct ParseError: LocalizedError, Equatable {
        var line: Int
        var message: String
        var errorDescription: String? { "Line \(line): \(message)" }
    }

    // MARK: Reading

    static func parse(_ text: String) throws -> Any {
        var reader = Reader(lines: try lines(of: text))
        guard !reader.lines.isEmpty else { return NSNull() }
        let value = try reader.node(at: 0, minimumIndent: 0)
        if value.next < reader.lines.count {
            let line = reader.lines[value.next]
            throw ParseError(line: line.number, message: "This line is indented differently from the lines above it.")
        }
        return value.value
    }

    private struct Line { var number: Int; var indent: Int; var text: String }

    /// Drops blank lines and comments and measures each line's indentation.
    private static func lines(of text: String) throws -> [Line] {
        var result: [Line] = []
        let raw = text.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false)
        for (offset, slice) in raw.enumerated() {
            let number = offset + 1
            var line = String(slice)
            if offset == 0, line.hasPrefix("\u{FEFF}") { line.removeFirst() }
            let indent = line.prefix { $0 == " " }.count
            if line.dropFirst(indent).first == "\t" { throw ParseError(line: number, message: "Indent with spaces, not tabs.") }
            let content = stripComment(String(line.dropFirst(indent))).trimmingCharacters(in: .whitespaces)
            if content.isEmpty { continue }
            if content == "---" {
                guard result.isEmpty else { throw ParseError(line: number, message: "Only one document per file.") }
                continue
            }
            if content == "..." || content.hasPrefix("--- ") || content.hasPrefix("%") {
                throw ParseError(line: number, message: "Only one plain document per file.")
            }
            result.append(Line(number: number, indent: indent, text: content))
        }
        return result
    }

    /// A `#` starts a comment at the start of a line or after a space, outside quotes.
    private static func stripComment(_ text: String) -> String {
        var quote: Character?
        var previous: Character = " "
        var index = text.startIndex
        while index < text.endIndex {
            let character = text[index]
            if let open = quote {
                if character == "\\", open == "\"" {
                    index = text.index(after: index)
                    if index == text.endIndex { break }
                } else if character == open { quote = nil }
            } else if character == "\"" || character == "'" {
                quote = character
            } else if character == "#", previous == " " || previous == "\t" {
                return String(text[..<index])
            }
            previous = character
            index = text.index(after: index)
        }
        return text
    }

    private struct Reader {
        var lines: [Line]

        /// The value whose first line is `index`, and the index after it.
        mutating func node(at index: Int, minimumIndent: Int) throws -> (value: Any, next: Int) {
            let line = lines[index]
            guard line.indent >= minimumIndent else { return (NSNull(), index) }
            if isSequenceItem(line.text) { return try sequence(at: index, indent: line.indent) }
            if try YAML.splitKey(line.text, line: line.number) != nil { return try mapping(at: index, indent: line.indent) }
            let value = try YAML.inline(line.text, line: line.number)
            if index + 1 < lines.count, lines[index + 1].indent > line.indent {
                throw ParseError(line: lines[index + 1].number, message: "A value cannot continue on the next line. Put it in quotes on one line.")
            }
            return (value, index + 1)
        }

        func isSequenceItem(_ text: String) -> Bool { text == "-" || text.hasPrefix("- ") }

        mutating func sequence(at start: Int, indent: Int) throws -> (value: Any, next: Int) {
            var items: [Any] = []
            var index = start
            while index < lines.count, lines[index].indent == indent, isSequenceItem(lines[index].text) {
                let line = lines[index]
                let rest = String(line.text.dropFirst(1).drop { $0 == " " })
                if rest.isEmpty {
                    if index + 1 < lines.count, lines[index + 1].indent > indent {
                        let child = try node(at: index + 1, minimumIndent: indent + 1)
                        items.append(child.value); index = child.next
                    } else { items.append(NSNull()); index += 1 }
                    continue
                }
                // `- key: value` or `- - item` opens a collection at the column after the dash.
                let column = indent + (line.text.count - rest.count)
                if try isSequenceItem(rest) || YAML.splitKey(rest, line: line.number) != nil {
                    lines[index] = Line(number: line.number, indent: column, text: rest)
                    let child = try node(at: index, minimumIndent: column)
                    items.append(child.value); index = child.next
                    continue
                }
                items.append(try YAML.inline(rest, line: line.number))
                index += 1
                if index < lines.count, lines[index].indent > indent {
                    throw ParseError(line: lines[index].number, message: "This line is indented more than the list item above it.")
                }
            }
            if index < lines.count, lines[index].indent > indent {
                throw ParseError(line: lines[index].number, message: "This line is indented more than the list above it.")
            }
            return (items, index)
        }

        mutating func mapping(at start: Int, indent: Int) throws -> (value: Any, next: Int) {
            var result: [String: Any] = [:]
            var index = start
            while index < lines.count, lines[index].indent == indent, !isSequenceItem(lines[index].text) {
                let line = lines[index]
                guard let (key, rest) = try YAML.splitKey(line.text, line: line.number) else {
                    throw ParseError(line: line.number, message: "Expected “key: value”.")
                }
                guard result[key] == nil else { throw ParseError(line: line.number, message: "“\(key)” appears twice.") }
                index += 1
                if !rest.isEmpty {
                    result[key] = try YAML.inline(rest, line: line.number)
                    if index < lines.count, lines[index].indent > indent {
                        throw ParseError(line: lines[index].number, message: "A value cannot continue on the next line. Put it in quotes on one line.")
                    }
                } else if index < lines.count, lines[index].indent > indent {
                    let child = try node(at: index, minimumIndent: indent + 1)
                    result[key] = child.value; index = child.next
                } else if index < lines.count, lines[index].indent == indent, isSequenceItem(lines[index].text) {
                    // A list may sit at its key's own indentation.
                    let child = try sequence(at: index, indent: indent)
                    result[key] = child.value; index = child.next
                } else { result[key] = NSNull() }
            }
            if index < lines.count, lines[index].indent > indent {
                throw ParseError(line: lines[index].number, message: "This line is indented more than the lines above it.")
            }
            return (result, index)
        }
    }

    /// `key: rest` when the line is a mapping entry. The key may be quoted.
    fileprivate static func splitKey(_ text: String, line: Int) throws -> (String, String)? {
        if let first = text.first, first == "\"" || first == "'" {
            var scanner = Scanner(text: text, line: line)
            guard let key = try? scanner.quoted() else { return nil }
            scanner.skipSpaces()
            guard scanner.peek == ":" else { return nil }
            scanner.advance()
            guard scanner.atEnd || scanner.peek == " " else { return nil }
            return (key, scanner.rest.trimmingCharacters(in: .whitespaces))
        }
        if let first = text.first, "[{".contains(first) { return nil }
        guard let range = text.range(of: ": ") ?? (text.hasSuffix(":") ? text.index(before: text.endIndex)..<text.endIndex : nil) else { return nil }
        let key = text[..<range.lowerBound].trimmingCharacters(in: .whitespaces)
        guard !key.isEmpty else { throw ParseError(line: line, message: "A key is missing before “:”.") }
        return (key, String(text[range.upperBound...]).trimmingCharacters(in: .whitespaces))
    }

    /// A value that fits on its line: a flow collection, a quoted string or a plain scalar.
    fileprivate static func inline(_ text: String, line: Int) throws -> Any {
        var scanner = Scanner(text: text, line: line)
        let value = try scanner.value(inFlow: false)
        scanner.skipSpaces()
        guard scanner.atEnd else { throw ParseError(line: line, message: "Unexpected text after the value: “\(scanner.rest)”.") }
        return value
    }

    private struct Scanner {
        let characters: [Character]
        let line: Int
        var position = 0
        init(text: String, line: Int) { characters = Array(text); self.line = line }

        var atEnd: Bool { position >= characters.count }
        var peek: Character? { atEnd ? nil : characters[position] }
        var rest: String { String(characters[min(position, characters.count)...]) }
        mutating func advance() { position += 1 }
        mutating func skipSpaces() { while peek == " " { advance() } }
        func fail(_ message: String) -> ParseError { ParseError(line: line, message: message) }

        mutating func value(inFlow: Bool) throws -> Any {
            skipSpaces()
            guard let first = peek else { return NSNull() }
            switch first {
            case "[": return try flowSequence()
            case "{": return try flowMapping()
            case "\"", "'": return try quoted()
            case "|", ">": throw fail("Block text (| or >) is not supported. Put the text in double quotes and write line breaks as \\n.")
            case "&", "*": throw fail("Anchors and aliases (& and *) are not supported.")
            case "!": throw fail("Tags (!) are not supported.")
            case "@", "`": throw fail("A value cannot start with “\(first)”. Put it in quotes.")
            default: return YAML.resolve(plain(inFlow: inFlow))
            }
        }

        mutating func plain(inFlow: Bool) -> String {
            var text = ""
            while let character = peek {
                if inFlow, ",]}".contains(character) { break }
                if inFlow, character == ":", position + 1 >= characters.count || characters[position + 1] == " " { break }
                text.append(character); advance()
            }
            return text.trimmingCharacters(in: .whitespaces)
        }

        mutating func quoted() throws -> String {
            guard let open = peek else { throw fail("Expected a quoted value.") }
            advance()
            var text = ""
            while let character = peek {
                advance()
                if open == "'" {
                    if character == "'" {
                        if peek == "'" { text.append("'"); advance(); continue }
                        return text
                    }
                    text.append(character)
                    continue
                }
                if character == "\"" { return text }
                guard character == "\\" else { text.append(character); continue }
                guard let escape = peek else { break }
                advance()
                switch escape {
                case "n": text.append("\n")
                case "t": text.append("\t")
                case "r": text.append("\r")
                case "b": text.append("\u{8}")
                case "f": text.append("\u{C}")
                case "0": text.append("\0")
                case "\"", "\\", "/", " ": text.append(escape)
                case "x": text.unicodeScalars.append(try scalar(digits: 2))
                case "u": text.unicodeScalars.append(try unicode())
                case "U": text.unicodeScalars.append(try scalar(digits: 8))
                default: throw fail("Unknown escape “\\\(escape)” in a quoted value.")
                }
            }
            throw fail("A quoted value is missing its closing \(open).")
        }

        mutating func hex(_ digits: Int) throws -> UInt32 {
            guard position + digits <= characters.count, let value = UInt32(String(characters[position..<position + digits]), radix: 16) else {
                throw fail("A \\x, \\u or \\U escape needs \(digits) hex digits.")
            }
            position += digits
            return value
        }
        mutating func scalar(digits: Int) throws -> Unicode.Scalar {
            guard let scalar = Unicode.Scalar(try hex(digits)) else { throw fail("An escape names a character that does not exist.") }
            return scalar
        }
        /// JSON writes characters outside the Basic Multilingual Plane as two \u escapes.
        mutating func unicode() throws -> Unicode.Scalar {
            let high = try hex(4)
            if (0xD800...0xDBFF).contains(high), position + 6 <= characters.count, characters[position] == "\\", characters[position + 1] == "u" {
                position += 2
                let low = try hex(4)
                if let scalar = Unicode.Scalar(0x10000 + ((high - 0xD800) << 10) + (low - 0xDC00)) { return scalar }
            }
            guard let scalar = Unicode.Scalar(high) else { throw fail("A \\u escape names half of a character.") }
            return scalar
        }

        mutating func flowSequence() throws -> [Any] {
            advance()
            var items: [Any] = []
            skipSpaces()
            if peek == "]" { advance(); return items }
            while true {
                items.append(try value(inFlow: true))
                skipSpaces()
                guard let next = peek else { throw fail("A [ list is missing its closing ].") }
                advance()
                if next == "]" { return items }
                guard next == "," else { throw fail("Expected “,” or “]” in a [ list.") }
                skipSpaces()
                if peek == "]" { advance(); return items }
            }
        }

        mutating func flowMapping() throws -> [String: Any] {
            advance()
            var result: [String: Any] = [:]
            skipSpaces()
            if peek == "}" { advance(); return result }
            while true {
                skipSpaces()
                let key: String
                if let first = peek, first == "\"" || first == "'" { key = try quoted() } else { key = plain(inFlow: true) }
                guard !key.isEmpty else { throw fail("A key is missing in a { map.") }
                skipSpaces()
                guard peek == ":" else { throw fail("Expected “:” after “\(key)” in a { map.") }
                advance()
                guard result[key] == nil else { throw fail("“\(key)” appears twice.") }
                result[key] = try value(inFlow: true)
                skipSpaces()
                guard let next = peek else { throw fail("A { map is missing its closing }.") }
                advance()
                if next == "}" { return result }
                guard next == "," else { throw fail("Expected “,” or “}” in a { map.") }
                skipSpaces()
                if peek == "}" { advance(); return result }
            }
        }
    }

    /// YAML 1.2 core schema: null, booleans, integers and decimals; anything else is text.
    fileprivate static func resolve(_ text: String) -> Any {
        switch text {
        case "", "~", "null", "Null", "NULL": return NSNull()
        case "true", "True", "TRUE": return NSNumber(value: true)
        case "false", "False", "FALSE": return NSNumber(value: false)
        default: break
        }
        if text.range(of: #"^[-+]?[0-9]+$"#, options: .regularExpression) != nil, let value = Int(text.hasPrefix("+") ? String(text.dropFirst()) : text) {
            return NSNumber(value: value)
        }
        if text.range(of: #"^[-+]?(\.[0-9]+|[0-9]+(\.[0-9]*)?)([eE][-+]?[0-9]+)?$"#, options: .regularExpression) != nil, let value = Double(text) {
            return NSNumber(value: value)
        }
        return text
    }

    // MARK: Writing

    /// How `string(from:)` lays out mappings: the order of their keys, and a
    /// comment to put above a key, after a blank line. Both get the path of
    /// keys down to the mapping (`[]` for the top, `["settings"]` under it).
    struct Layout {
        var order: (_ path: [String], _ keys: [String]) -> [String] = { _, keys in keys.sorted() }
        var comment: (_ path: [String], _ key: String) -> String? = { _, _ in nil }
    }

    /// Block style, two-space indentation, keys in name order unless `layout`
    /// says otherwise, strings quoted only when they would otherwise read back
    /// as something else.
    static func string(from object: Any, layout: Layout = Layout()) -> String {
        var lines: [String] = []
        if let scalar = inlineValue(object) { lines.append(scalar) } else { write(object, indent: 0, path: [], layout: layout, into: &lines) }
        return lines.joined(separator: "\n") + "\n"
    }

    /// A scalar or an empty collection, on one line; nil for anything that needs lines of its own.
    private static func inlineValue(_ value: Any) -> String? {
        if let dictionary = value as? [String: Any] { return dictionary.isEmpty ? "{}" : nil }
        if let array = value as? [Any] { return array.isEmpty ? "[]" : nil }
        if value is NSNull { return "null" }
        if let number = value as? NSNumber {
            if CFGetTypeID(number) == CFBooleanGetTypeID() { return number.boolValue ? "true" : "false" }
            return number.stringValue
        }
        if let text = value as? String { return scalar(text) }
        return scalar(String(describing: value))
    }

    private static func write(_ value: Any, indent: Int, path: [String], layout: Layout, into lines: inout [String]) {
        let pad = String(repeating: " ", count: indent)
        if let dictionary = value as? [String: Any] {
            let keys = layout.order(path, Array(dictionary.keys))
            for key in keys + dictionary.keys.sorted().filter({ !keys.contains($0) }) {
                guard let child = dictionary[key] else { continue }
                if let comment = layout.comment(path, key) {
                    if let last = lines.last, !last.isEmpty { lines.append("") }
                    lines += comment.split(separator: "\n", omittingEmptySubsequences: false).map { "\(pad)# \($0)" }
                }
                if let inline = inlineValue(child) { lines.append("\(pad)\(scalar(key)): \(inline)") }
                else { lines.append("\(pad)\(scalar(key)):"); write(child, indent: indent + 2, path: path + [key], layout: layout, into: &lines) }
            }
        } else if let array = value as? [Any] {
            for item in array {
                if let inline = inlineValue(item) { lines.append("\(pad)- \(inline)"); continue }
                // The first line of a nested collection shares the dash's line; comments go above it.
                var nested: [String] = []
                write(item, indent: indent + 2, path: path + ["-"], layout: layout, into: &nested)
                if let index = nested.firstIndex(where: { line in
                    let text = line.trimmingCharacters(in: .whitespaces)
                    return !text.isEmpty && !text.hasPrefix("#")
                }) {
                    var first = nested[index]
                    first.replaceSubrange(first.startIndex..<first.index(first.startIndex, offsetBy: indent + 2), with: pad + "- ")
                    nested[index] = first
                }
                lines.append(contentsOf: nested)
            }
        }
    }

    /// Plain when it reads back as the same text, double-quoted otherwise.
    static func scalar(_ text: String) -> String {
        let safe = text.range(of: #"^[A-Za-z0-9_./(][A-Za-z0-9 _./()+,=-]*$"#, options: .regularExpression) != nil
            && !text.hasSuffix(" ") && !text.contains(": ") && !text.contains(" #")
        if safe, resolve(text) as? String == text { return text }
        if let data = try? JSONSerialization.data(withJSONObject: text, options: [.fragmentsAllowed, .withoutEscapingSlashes]),
           let quoted = String(data: data, encoding: .utf8) { return quoted }
        return "\"\(text)\""
    }
}
