import Foundation

/// Cleans the seams between sentences in a hands-free session. When a sentence is cut at a pause, the recognizer
/// can emit leftover marks at the start of the next one (",..", "?,....") and stray ellipses for hesitations.
public enum Segmenting {
    private static let marks = ",.;:!?…"
    private static let runPattern = try! NSRegularExpression(pattern: "\\s*(?:[,.;:!?…]\\s*){2,}|\\s*…\\s*")
    /// Text ending in a dotted abbreviation missing only its last period: "p.m", "e.g", "U.S".
    private static let abbreviation = try! NSRegularExpression(pattern: "(?:^|[^\\p{L}.])(?:\\p{L}\\.)+\\p{L}$")

    /// Collapses runs of punctuation to the single mark that matters and drops hesitation ellipses.
    public static func tidy(_ text: String) -> String {
        let source = text as NSString
        var output = ""
        var cursor = 0
        for match in runPattern.matches(in: text, range: NSRange(location: 0, length: source.length)) {
            output += source.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
            let run = source.substring(with: match.range).filter { !$0.isWhitespace }
            // "U.S.?", "3 p.m., and", "e.g., chips" — an abbreviation's period followed by a real mark is correct as written.
            let before = match.range.location > 0 ? source.substring(with: NSRange(location: match.range.location - 1, length: 1)) : ""
            let lead = source.substring(with: NSRange(location: max(0, match.range.location - 12), length: min(12, match.range.location)))
            let dotted = run.count == 2 && run.first == "." && ",;:?!".contains(run.last!) && abbreviation.firstMatch(in: lead, range: NSRange(location: 0, length: (lead as NSString).length)) != nil
            if dotted || (run == ".?" || run == ".!") && before.first?.isUppercase == true {
                output += source.substring(with: match.range)
            } else {
                output += replacement(for: run)
            }
            cursor = match.range.location + match.range.length
        }
        output += source.substring(from: cursor)
        // Normalize spacing around what was collapsed.
        output = output.replacingOccurrences(of: "[ \\t]+([,.;:!?])", with: "$1", options: .regularExpression)
        output = output.replacingOccurrences(of: "[ \\t]{2,}", with: " ", options: .regularExpression)
        return output.trimmingCharacters(in: .whitespaces)
    }

    /// The text to insert for `next`, given the sentence inserted before it in the same session.
    public static func piece(after previous: String?, next: String, sameField: Bool) -> String {
        let tidied = tidy(next)
        let lead = tidied.prefix { marks.contains($0) || $0.isWhitespace }
        let body = String(tidied.dropFirst(lead.count))
        let terminal = lead.contains("?") ? "?" : lead.contains("!") ? "!" : (lead.contains(".") || lead.contains("…")) ? "." : nil
        // A period the recognizer emitted late belongs to the previous sentence, if that one didn't end yet.
        if sameField, let previous, let last = previous.last, !(marks + "\n").contains(last), !last.isWhitespace, let terminal {
            return body.isEmpty ? terminal : terminal + " " + capitalizedFirst(body)
        }
        guard !body.isEmpty else { return "" }
        return Joining.separator(after: previous, before: body, sameField: sameField) + body
    }

    private static func replacement(for run: String) -> String {
        let dots = run.filter { $0 == "." }.count
        let ellipsisOnly = run.allSatisfy { $0 == "." || $0 == "…" } && (run.contains("…") || dots >= 3)
        if ellipsisOnly { return " " }
        for mark in ["?", "!", ".", ";", ":", ","] where run.contains(mark) || (mark == "." && run.contains("…")) {
            return mark + " "
        }
        return " "
    }
    private static func capitalizedFirst(_ text: String) -> String {
        guard let first = text.first, first.isLowercase else { return text }
        return first.uppercased() + text.dropFirst()
    }
}
