import Foundation

/// Learns from a correction the person made by hand. After Wisp inserted a sentence, if they retyped exactly one word
/// of it in the field (a name the recognizer got wrong, say), that word becomes a dictionary entry.
public enum Corrections {
    /// The one word the person retyped in a sentence Wisp inserted, as a dictionary entry (`learned: true`), or nil.
    /// `isWord` reports whether a word is ordinary vocabulary (a spell checker): a retyped ordinary word is not learned.
    public static func learned(inserted: String, field: String, isWord: (String) -> Bool) -> Replacement? {
        let pattern = try! NSRegularExpression(pattern: "[\\p{L}\\p{N}](?:[\\p{L}\\p{N}'’._-]*[\\p{L}\\p{N}])?")
        func tokens(_ text: String) -> [String] {
            pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
                Range(match.range, in: text).map { String(text[$0]) }
            }
        }
        let said = tokens(inserted), typed = tokens(field)
        let n = said.count
        guard n >= 3, typed.count >= n else { return nil }

        var found: [String: (heard: String, written: String)] = [:]
        for start in 0...(typed.count - n) {
            let window = Array(typed[start..<start + n])
            let exact = (0..<n).filter { said[$0] != window[$0] }
            // The sentence is in the field unchanged, so nothing was corrected.
            if exact.isEmpty { return nil }
            let letters = (0..<n).filter { said[$0].lowercased() != window[$0].lowercased() }
            let position: Int
            if letters.count == 1 {
                position = letters[0]
            } else if letters.isEmpty && exact.count == 1 {
                position = exact[0]   // Only the case of one word changed ("github" → "GitHub").
            } else {
                continue
            }
            found[said[position] + "\u{1}" + window[position]] = (said[position], window[position])
        }
        guard found.count == 1, let pair = found.values.first else { return nil }

        let heard = pair.heard, written = pair.written
        guard written.count >= 3, written.contains(where: { $0.isLetter }), lowercasedFirst(heard) != lowercasedFirst(written) else { return nil }
        let innerCapital = written.dropFirst().contains(where: { $0.isUppercase })
        if heard.lowercased() == written.lowercased() {
            guard innerCapital else { return nil }
        } else {
            guard Vocabulary.similarity(heard.lowercased(), written.lowercased()) >= 0.5, !isWord(written) || innerCapital else { return nil }
        }
        return Replacement(spoken: heard, written: written, learned: true)
    }

    /// The word with only its first letter lower-cased, so a capital at the start of a sentence doesn't count as a change.
    private static func lowercasedFirst(_ word: String) -> String {
        String(word.prefix(1)).lowercased() + String(word.dropFirst())
    }
}
