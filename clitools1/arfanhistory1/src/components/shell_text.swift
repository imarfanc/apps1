/// The part a character plays in a shell command. Meant for coloring, not for understanding the command.
enum ShellRole {
    case plain, program, flag, string
}

/// One role per piece of text, where a piece is what gets drawn as one character. Text cut off anywhere is fine.
func shellRoles(_ pieces: [String]) -> [ShellRole] {
    // Words that come before a program rather than being the last word on it.
    let leading: Set = ["sudo", "command", "builtin", "exec", "env", "time", "nohup", "do", "then", "else", "if", "elif", "while", "until", "!", "{"]
    var roles = [ShellRole](repeating: .plain, count: pieces.count)
    var wantsProgram = true
    var index = 0
    while index < pieces.count {
        if [" ", "\t"].contains(pieces[index]) {
            index += 1
            continue
        }
        if ["|", "&", ";", "(", ")", "↵"].contains(pieces[index]) {
            wantsProgram = true
            index += 1
            continue
        }
        // A word runs to the next unquoted space or operator.
        let start = index
        var quote: String?
        var quoted: [Int] = []
        while index < pieces.count {
            let piece = pieces[index]
            if let open = quote {
                quoted.append(index)
                if piece == "\\", open == "\"", index + 1 < pieces.count {
                    index += 1
                    quoted.append(index)
                } else if piece == open {
                    quote = nil
                }
            } else if piece == "'" || piece == "\"" {
                quote = piece
                quoted.append(index)
            } else if piece == "\\" {
                index += 1
            } else if [" ", "\t", "|", "&", ";", "(", ")", "↵"].contains(piece) {
                break
            }
            index += 1
        }
        index = min(index, pieces.count)
        let word = pieces[start..<index].joined()
        let name = word.prefix { $0 == "_" || $0.isLetter || $0.isNumber }
        let isAssignment = !name.isEmpty && word.dropFirst(name.count).first == "="
        var role = ShellRole.plain
        if word.hasPrefix("-") {
            role = .flag
        } else if wantsProgram, !isAssignment {
            role = .program
            wantsProgram = leading.contains(word)
        }
        for position in start..<index { roles[position] = role }
        if role != .program { for position in quoted { roles[position] = .string } }
    }
    return roles
}
