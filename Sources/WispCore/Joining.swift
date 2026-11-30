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
    /// The text to put before the first sentence typed into a field, given the character just before the cursor
    /// there: a space after a word, a number or a sentence or clause mark ("…on Thursday." then "Mike, check…";
    /// "…is done" then "How's it going", not "doneHow's"). Nothing at the start of a field, after a space or line break,
    /// after an opening bracket or quote, or before punctuation.
    public static func lead(before: Character?, next: String) -> String {
        guard let before, let first = next.first else { return "" }
        if first.isWhitespace || ",.;:!?)]}%".contains(first) { return "" }
        return before.isLetter || before.isNumber || ".!?…,;:)]}”".contains(before) ? " " : ""
    }
}
