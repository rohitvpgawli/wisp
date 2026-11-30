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
        guard n >= 3, typed.count >= n - 2 else { return nil }

        var found: [String: (heard: String, written: String)] = [:]
        for start in stride(from: 0, through: typed.count - n, by: 1) {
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
        guard found.count <= 1 else { return nil }
        guard let pair = found.values.first ?? merged(said: said, typed: typed) else { return nil }

        let heard = pair.heard, written = pair.written
        // The heard word with text stuck to one end isn't a respelling: the paste ran into the text around it
        // ("…was done" + "How's it going" reads as "doneHow's"), so nothing was corrected.
        let lowHeard = heard.lowercased(), lowWritten = written.lowercased()
        guard lowWritten == lowHeard || !(lowWritten.hasPrefix(lowHeard) || lowWritten.hasSuffix(lowHeard)) else { return nil }
        guard written.count >= 3, written.contains(where: { $0.isLetter }), lowercasedFirst(heard) != lowercasedFirst(written) else { return nil }
        let innerCapital = written.dropFirst().contains(where: { $0.isUppercase })
        if heard.lowercased() == written.lowercased() {
            guard innerCapital else { return nil }
        } else {
            guard Vocabulary.similarity(heard.replacingOccurrences(of: " ", with: "").lowercased(), written.lowercased()) >= 0.5,
                  !isWord(written) || innerCapital else { return nil }
        }
        return Replacement(spoken: heard, written: written, learned: true)
    }

    /// Two or three heard words the person retyped as one ("cube CTL" → "kubectl", "get hub" → "GitHub"),
    /// with every other word of the sentence in place. `heard` is the spoken phrase.
    private static func merged(said: [String], typed: [String]) -> (heard: String, written: String)? {
        let n = said.count
        var found: [String: (heard: String, written: String)] = [:]
        for span in 2...3 where n - span + 1 >= 3 && typed.count >= n - span + 1 {
            let length = n - span + 1
            for start in 0...(typed.count - length) {
                let window = Array(typed[start..<start + length])
                for i in 0...(n - span) {
                    let before = (0..<i).allSatisfy { said[$0].lowercased() == window[$0].lowercased() }
                    let after = (i + span..<n).allSatisfy { said[$0].lowercased() == window[$0 - span + 1].lowercased() }
                    guard before && after else { continue }
                    let heard = said[i..<i + span].joined(separator: " "), written = window[i]
                    // Only a respelling: the letters must be close to the words run together.
                    // and closer than to any one of them, or it's one retyped word next to a deleted one ("cubernetes cluster" → "Kubernetes").
                    let joined = Vocabulary.similarity(heard.replacingOccurrences(of: " ", with: "").lowercased(), written.lowercased())
                    guard joined >= 0.5, said[i..<i + span].allSatisfy({ Vocabulary.similarity($0.lowercased(), written.lowercased()) < joined }) else { continue }
                    found[heard + "\u{1}" + written] = (heard, written)
                }
            }
        }
        return found.count == 1 ? found.values.first : nil
    }

    /// The word with only its first letter lower-cased, so a capital at the start of a sentence doesn't count as a change.
    private static func lowercasedFirst(_ word: String) -> String {
        String(word.prefix(1)).lowercased() + String(word.dropFirst())
    }
}
