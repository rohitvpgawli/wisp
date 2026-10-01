import Foundation

/// Finds names and terms the person fixed by hand after Wisp typed a sentence, as dictionary suggestions.
/// Conservative by design: only one-for-one swaps of a similar-looking word for a capitalized or numbered term.
public enum Corrections {
    public struct Suggestion: Equatable, Hashable {
        public var heard: String
        public var meant: String
        public init(heard: String, meant: String) { self.heard = heard; self.meant = meant }
        public var key: String { heard.lowercased() + "→" + meant }
    }

    /// Compares what Wisp inserted with the field's text now. Returns nothing unless the sentence is clearly still
    /// there with at most two words changed.
    public static func suggest(inserted: String, field: String) -> [Suggestion] {
        let said = tokens(inserted)
        let now = tokens(field)
        guard said.count >= 3, now.count >= said.count, !field.contains(inserted.trimmingCharacters(in: .whitespaces)) else { return [] }
        // The window of the field that best matches the inserted sentence, word for word.
        var best: (start: Int, matches: Int)?
        for start in 0...(now.count - said.count) {
            let matches = zip(said, now[start..<start + said.count]).filter { $0.lowercased() == $1.lowercased() }.count
            if matches > (best?.matches ?? -1) { best = (start, matches) }
        }
        guard let best, best.matches >= said.count - 2, best.matches < said.count else { return [] }
        return zip(said, now[best.start..<best.start + said.count]).compactMap { heard, meant in
            guard heard.lowercased() != meant.lowercased(),
                  meant.contains(where: { $0.isUppercase || $0.isNumber }),
                  similarity(heard.lowercased(), meant.lowercased()) >= 0.5 else { return nil }
            return Suggestion(heard: heard, meant: meant)
        }
    }

    /// Words without surrounding punctuation.
    static func tokens(_ text: String) -> [String] {
        text.split(whereSeparator: \.isWhitespace)
            .map { $0.trimmingCharacters(in: .punctuationCharacters.union(.symbols)) }
            .filter { !$0.isEmpty }
    }
    /// 1 − edit distance / longer length.
    static func similarity(_ a: String, _ b: String) -> Double {
        let x = Array(a), y = Array(b)
        guard !x.isEmpty, !y.isEmpty else { return 0 }
        var row = Array(0...y.count)
        for i in 1...x.count {
            var previous = row[0]; row[0] = i
            for j in 1...y.count {
                let saved = row[j]
                row[j] = min(row[j] + 1, row[j - 1] + 1, previous + (x[i - 1] == y[j - 1] ? 0 : 1))
                previous = saved
            }
        }
        return 1 - Double(row[y.count]) / Double(max(x.count, y.count))
    }
}
