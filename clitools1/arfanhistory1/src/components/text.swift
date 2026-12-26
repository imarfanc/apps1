import Darwin
import locale_h

/// wcwidth only knows about Unicode in a UTF-8 locale.
private let localeReady: Bool = setlocale(LC_CTYPE, "UTF-8") != nil

/// One drawn character and the columns it takes.
struct Cell: Equatable {
    var text: String
    var width: Int
}

/// Splits text into what can be drawn. Nothing that could steer the terminal survives, so any bytes are safe to show.
func displayCells(_ text: String) -> [Cell] {
    _ = localeReady
    return text.map { character in
        if character == "\n" || character == "\r\n" { return Cell(text: "↵", width: 1) }
        if character == "\t" { return Cell(text: " ", width: 1) }
        let scalars = character.unicodeScalars
        let base = scalars.first!
        if base.value < 0x20 || base.value == 0x7F {
            return Cell(text: "^" + String(UnicodeScalar(UInt8(base.value ^ 0x40))), width: 2)
        }
        // Marks that reorder text could make a command read as something else.
        let hidden = scalars.contains {
            [0x061C, 0x200E, 0x200F].contains($0.value) || (0x202A...0x202E).contains($0.value) || (0x2066...0x2069).contains($0.value)
        }
        let width = Int(wcwidth(wchar_t(bitPattern: base.value)))
        if hidden || width < 0 { return Cell(text: "�", width: 1) }
        let emoji = base.properties.isEmojiPresentation || scalars.contains { $0.value == 0xFE0F }
        return Cell(text: String(character), width: emoji ? 2 : width)
    }
}

/// Cuts to `room` columns, ending in an ellipsis when something is left out.
func fit(_ cells: [Cell], _ room: Int) -> [Cell] {
    var used = 0
    var end = 0
    var endWithEllipsis = 0
    for cell in cells {
        used += cell.width
        if used > room { return cells.prefix(endWithEllipsis) + [Cell(text: "…", width: 1)] }
        end += 1
        if used <= room - 1 { endWithEllipsis = end }
    }
    return cells
}
