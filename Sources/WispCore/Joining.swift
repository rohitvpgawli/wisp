import Foundation

/// How consecutive dictated sentences join when inserted one after another.
public enum Joining {
    /// The text to put between what was already inserted and the next sentence.
    /// A space only when continuing in the same field after a word or punctuation mark.
    public static func separator(after previous: String?, before next: String, sameField: Bool) -> String {
        guard sameField, let last = previous?.last, let first = next.first else { return "" }
        if last.isWhitespace || last.isNewline { return "" }
        if first.isWhitespace || first.isNewline || ",.;:!?)]}%".contains(first) { return "" }
        return " "
    }
}
