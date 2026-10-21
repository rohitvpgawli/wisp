import Foundation

/// Names on the screen (file names, camelCase and snake_case identifiers) and the spoken words that spell them.
/// In an editor or terminal, "notes widget dot swift" becomes `NotesWidget.swift` when that name is in the window.
/// Pure text: the names come from `ScreenVocabulary` (Accessibility), and nothing leaves the Mac.
public enum ScreenTerms {
    /// File extensions a name may end with ("NotesWidget.swift"). Any other dotted suffix is not treated as one.
    static let extensions: Set<String> = [
        "swift", "ts", "tsx", "js", "jsx", "mjs", "py", "rb", "go", "rs", "java", "kt", "md", "json", "yaml", "yml",
        "toml", "css", "scss", "html", "sh", "c", "h", "cpp", "hpp", "m", "mm", "sql", "txt", "lock", "env",
    ]

    /// The words of a name, lowercased, without its file extension: "NotesWidget.swift" → ["notes", "widget"],
    /// "HTTPServer" → ["http", "server"], "gpt4o" → ["gpt4o"] (digits never split a word).
    public static func parts(of name: String) -> [String] {
        let stem = fileExtension(name).map { String(name.dropLast($0.count + 1)) } ?? name
        var words: [String] = []
        var word = ""
        func finish() {
            if !word.isEmpty { words.append(word.lowercased()) }
            word = ""
        }
        let characters = Array(stem)
        for (index, character) in characters.enumerated() {
            guard character.isLetter || character.isNumber else {
                finish()   // "_", "-", "." and anything else separate words
                continue
            }
            if character.isUppercase, !word.isEmpty {
                // lower→Upper ("notesWidget"), digit→Upper ("Base64Encoder"), and the end of an acronym ("HTTPServer").
                let before = characters[index - 1]
                let nextIsLower = index + 1 < characters.count && characters[index + 1].isLowercase
                if before.isLowercase || before.isNumber || (before.isUppercase && nextIsLower) { finish() }
            }
            word.append(character)
        }
        finish()
        return words
    }

    /// The known file extension a name ends with, as written ("swift" in "NotesWidget.swift"), or nil.
    static func fileExtension(_ name: String) -> String? {
        guard let dot = name.lastIndex(of: "."), name.index(after: dot) < name.endIndex else { return nil }
        let ext = String(name[name.index(after: dot)...])
        return extensions.contains(ext.lowercased()) ? ext : nil
    }

    /// Identifier-like names in on-screen text, most frequent first (then longer first, then alphabetical).
    /// Keeps camelCase, PascalCase, snake_case and file names; plain words, "well-known" and "Model" alone are left out.
    public static func extract(_ texts: [String], limit: Int = 300) -> [String] {
        let tokens = try! NSRegularExpression(pattern: "[A-Za-z_][A-Za-z0-9_]*(?:[.\\-][A-Za-z0-9_]+)*")
        var counts: [String: Int] = [:]
        for text in texts {
            for match in tokens.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                guard let range = Range(match.range, in: text) else { continue }
                let token = String(text[range]).trimmingCharacters(in: CharacterSet(charactersIn: "."))
                if isName(token) { counts[token, default: 0] += 1 }
            }
        }
        return counts.sorted {
            if $0.value != $1.value { return $0.value > $1.value }
            if $0.key.count != $1.key.count { return $0.key.count > $1.key.count }
            return $0.key < $1.key
        }
        .prefix(max(limit, 0))
        .map(\.key)
    }

    /// Whether a token from the screen looks like a name worth matching spoken words against.
    static func isName(_ token: String) -> Bool {
        let words = parts(of: token)
        guard !words.isEmpty, token.count <= 60,
              words.allSatisfy({ $0.count >= 2 || $0.allSatisfy(\.isNumber) }) else { return false }
        if fileExtension(token) != nil { return true }   // "Model.swift" is a name even as one word
        // Without an extension, a dot or hyphen means prose ("well-known", "done.Then"), so only _ or camelCase count.
        guard words.count >= 2, !token.contains("."), !token.contains("-") else { return false }
        return token.contains("_") || (token.dropFirst().contains(where: \.isUppercase) && token.contains(where: \.isLowercase))
    }

    /// Joins spoken words that spell one of `terms` into that name: "open notes widget dot swift" → "open NotesWidget.swift"
    /// with `NotesWidget.swift` in `terms`. A spoken extension is needed for a one-word name ("model" stays "model"
    /// unless "model dot swift" is said). A sentence-final period is left alone.
    public static func apply(_ text: String, terms: [String]) -> String {
        let edge = "(?<![\\p{L}\\p{N}_])"
        let end = "(?![\\p{L}\\p{N}_])"
        var output = text
        // Longer names first, so "NotesWidget.swift" takes "notes widget dot swift" before "NotesWidget" can.
        let ordered = terms.sorted { (parts(of: $0).count, $0.count) > (parts(of: $1).count, $1.count) }
        for term in ordered {
            let words = parts(of: term)
            guard !words.isEmpty else { continue }
            let ext = fileExtension(term)
            guard words.count >= 2 || ext != nil else { continue }
            let spoken = words.map { NSRegularExpression.escapedPattern(for: $0) }.joined(separator: "(?: +|-)")
            if let ext {
                let base = String(term.dropLast(ext.count + 1))
                let suffix = "(?: *(?:dot +|\\.)" + NSRegularExpression.escapedPattern(for: ext) + ")"
                output = replace(output, edge + spoken + suffix + end, with: term)
                if words.count >= 2 { output = replace(output, edge + spoken + end, with: base) }
            } else {
                output = replace(output, edge + spoken + end, with: term)
            }
        }
        return output
    }

    /// Replaces every case-insensitive match of `pattern` in `text` with `replacement`, taken literally.
    private static func replace(_ text: String, _ pattern: String, with replacement: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return text }
        var output = text
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            guard let range = Range(match.range, in: output) else { continue }
            output.replaceSubrange(range, with: replacement)
        }
        return output
    }
}
