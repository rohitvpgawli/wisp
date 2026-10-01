import Foundation

/// What cleanup changed, word by word, for showing in the notch: the inserted sentence with every word that was
/// said but removed (fillers, corrected-away phrases) left in place and marked.
public enum Receipt {
    public struct Mark: Equatable {
        public var text: String
        /// Said but not inserted: a filler, stutter, or corrected-away phrase.
        public var removed: Bool
        /// Inserted but not said that way: a formatted number or a corrected name.
        public var added: Bool
        public init(text: String, removed: Bool, added: Bool = false) { self.text = text; self.removed = removed; self.added = added }
    }

    public static func marks(said: String, inserted: String) -> [Mark] {
        let a = said.split(whereSeparator: \.isWhitespace).map(String.init)
        let b = inserted.split(whereSeparator: \.isWhitespace).map(String.init)
        let na = a.map(key), nb = b.map(key)
        // Longest common subsequence over normalized words.
        var table = Array(repeating: Array(repeating: 0, count: nb.count + 1), count: na.count + 1)
        for i in stride(from: na.count - 1, through: 0, by: -1) {
            for j in stride(from: nb.count - 1, through: 0, by: -1) {
                table[i][j] = na[i] == nb[j] && !na[i].isEmpty ? table[i + 1][j + 1] + 1 : max(table[i + 1][j], table[i][j + 1])
            }
        }
        var marks: [Mark] = []
        var i = 0, j = 0
        while i < a.count || j < b.count {
            if i < a.count, j < b.count, na[i] == nb[j], !na[i].isEmpty { marks.append(Mark(text: b[j], removed: false)); i += 1; j += 1 }
            else if i < a.count, j == b.count || table[i + 1][j] >= table[i][j + 1] { marks.append(Mark(text: a[i], removed: true)); i += 1 }
            else { marks.append(Mark(text: b[j], removed: false, added: true)); j += 1 }
        }
        return marks
    }
    /// Whether cleanup removed anything worth showing.
    public static func hasRemovals(_ marks: [Mark]) -> Bool { marks.contains { $0.removed && !key($0.text).isEmpty } }
    /// Separate things Wisp fixed: each unbroken run of removed or replaced words counts once.
    public static func fixCount(_ marks: [Mark]) -> Int {
        var count = 0, inFix = false
        for mark in marks {
            let changed = (mark.removed || mark.added) && !key(mark.text).isEmpty
            if changed && !inFix { count += 1 }
            inFix = changed
        }
        return count
    }
    public static func plain(_ marks: [Mark]) -> String { marks.map(\.text).joined(separator: " ") }
    private static func key(_ word: String) -> String { word.lowercased().filter { $0.isLetter || $0.isNumber } }
}
