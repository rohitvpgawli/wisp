import Foundation

public struct Replacement: Codable, Identifiable, Equatable {
    public var id = UUID()
    public var spoken: String
    public var written: String
    public init(spoken: String, written: String) { self.spoken = spoken; self.written = written }
}

public enum TextProcessor {
    public static func process(_ input: String, commands: Bool, cleanup: Bool = false, dictionary: [Replacement], snippets: [Replacement]) -> String {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard hasWords(text) else { return "" }
        text = Segmenting.tidy(text)
        let trigger = text.trimmingCharacters(in: .punctuationCharacters).lowercased()
        if let snippet = snippets.first(where: { !$0.spoken.isEmpty && $0.spoken.lowercased() == trigger }) { return snippet.written }
        if cleanup { text = Formatting.clean(text) }
        for item in dictionary.sorted(by: { $0.spoken.count > $1.spoken.count }) where !item.spoken.isEmpty {
            text = replace(text, phrase: item.spoken, with: item.written)
        }
        if commands {
            let rules = [("new paragraph", "\n\n"), ("new line", "\n"), ("question mark", "?"), ("exclamation mark", "!"), ("open paren", "("), ("close paren", ")"), ("open bracket", "["), ("close bracket", "]"), ("semicolon", ";"), ("comma", ","), ("full stop", "."), ("rocket emoji", "🚀")]
            var protected: [(String, String)] = []
            for (index, rule) in rules.enumerated() {
                let token = "WISPLITERAL\(index)TOKEN"
                if text.range(of: "literally " + rule.0, options: .caseInsensitive) != nil {
                    text = replace(text, phrase: "literally " + rule.0, with: token)
                    protected.append((token, rule.0))
                }
            }
            for rule in rules { text = replace(text, phrase: rule.0, with: rule.1) }
            text = text.replacingOccurrences(of: "[ \\t]+([,;.!?\\)\\]])", with: "$1", options: .regularExpression)
            text = text.replacingOccurrences(of: "([\\(\\[])[ \\t]+", with: "$1", options: .regularExpression)
            text = text.replacingOccurrences(of: "[ \\t]*\\n[ \\t]*", with: "\n", options: .regularExpression)
            for (token, literal) in protected { text = text.replacingOccurrences(of: token, with: literal) }
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    /// Whether recognized text contains any spoken content, as opposed to stray punctuation like "," or "…".
    public static func hasWords(_ text: String) -> Bool { text.contains { $0.isLetter || $0.isNumber } }
    private static func replace(_ text: String, phrase: String, with replacement: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: "(?<![\\p{L}\\p{N}_])" + NSRegularExpression.escapedPattern(for: phrase) + "(?![\\p{L}\\p{N}_])", options: .caseInsensitive) else { return text }
        return regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: NSRegularExpression.escapedTemplate(for: replacement))
    }
}
