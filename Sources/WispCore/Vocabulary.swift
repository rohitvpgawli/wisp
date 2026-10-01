import Foundation

/// Snaps near-miss spellings to the person's own names and terms ("Kubernetis" → "Kubernetes"), since Apple's
/// general recognizer ignores vocabulary hints. Never touches real words, short words, or multi-word terms.
public enum Vocabulary {
    public static let minimumLength = 5
    public static let threshold = 0.8

    /// `isWord` reports whether a word is ordinary vocabulary (a spell checker), so those are never changed.
    public static func correct(_ text: String, terms: [String], isWord: (String) -> Bool) -> String {
        let candidates = terms.filter { !$0.contains(" ") && $0.count >= minimumLength }
        guard !candidates.isEmpty else { return text }
        let lowered = Set(candidates.map { $0.lowercased() })
        let pattern = try! NSRegularExpression(pattern: "[\\p{L}\\p{N}][\\p{L}\\p{N}'’]*")
        var output = text
        for match in pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            guard let range = Range(match.range, in: text) else { continue }
            let token = String(text[range])
            if let replacement = snap(token, to: candidates, known: lowered, isWord: isWord), let target = Range(match.range, in: output) {
                output.replaceSubrange(target, with: replacement)
            }
        }
        return output
    }

    private static func snap(_ token: String, to terms: [String], known: Set<String>, isWord: (String) -> Bool) -> String? {
        let normalized = token.replacingOccurrences(of: "’", with: "'")
        guard !known.contains(normalized.lowercased()) else { return nil }
        // A real possessive keeps its "'s"; a stray apostrophe from the recognizer ("Kuberneti's") does not.
        let base = normalized.hasSuffix("'s") ? String(normalized.dropLast(2)) : nil
        let flat = normalized.replacingOccurrences(of: "'", with: "")
        var best: (term: String, score: Double, possessive: Bool)?
        for term in terms {
            let lower = term.lowercased()
            for (form, possessive) in [(flat, false), (base, true)] {
                guard let form, form.count >= minimumLength - 1, form.first?.lowercased() == lower.first.map(String.init),
                      !known.contains(form.lowercased()) || possessive else { continue }
                if possessive && form.lowercased() == lower { return nil }   // "Priya's" is already right.
                let score = Corrections.similarity(form.lowercased(), lower)
                if score >= threshold, score > (best?.score ?? 0) { best = (term, score, possessive) }
            }
        }
        guard let best, !isWord(flat), !(best.possessive && isWord(base ?? "")) else { return nil }
        return best.possessive ? best.term + "'s" : best.term
    }
}
