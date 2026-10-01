import Foundation

/// Decides whether an AI-cleaned sentence can replace what was said. The model may only remove fillers,
/// resolve self-corrections and fix punctuation; anything that adds words, answers, or rewrites is rejected.
public enum CleanupCheck {
    /// Words whose loss changes what was meant; the AI may never drop one the speaker said.
    static let protected: Set<String> = ["maybe", "also", "probably", "possibly", "not", "never", "no", "don't", "doesn't", "didn't", "can't",
                                         "cannot", "won't", "wouldn't", "shouldn't", "isn't", "aren't", "wasn't", "only", "always", "definitely"]
    private static let correctionCue = try! NSRegularExpression(pattern: "(?i)\\b(no|nope|wait|i mean|sorry|actually|make (?:that|it)|scratch that|sketch that|rather|correction)\\b")
    /// Whether the speaker seems to correct themselves, which is the only case the AI pass is for.
    public static func hasCorrection(_ text: String) -> Bool {
        correctionCue.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }
    public static func accept(original: String, cleaned: String) -> Bool {
        let said = words(original)
        let kept = words(cleaned)
        guard !kept.isEmpty, !said.isEmpty else { return false }
        // A correction cue like "no" may go; any other meaning-carrying word must survive.
        let cues: Set<String> = ["no"]
        let droppedMeaning = Set(said).intersection(protected).subtracting(cues).subtracting(kept)
        guard droppedMeaning.isEmpty else { return false }
        // Dropping the correction words ("no", "scratch that") without dropping what was corrected away
        // leaves both versions and loses the signal of which one was meant; the original reads better.
        var remaining = kept.reduce(into: [String: Int]()) { $0[$1, default: 0] += 1 }
        let removed = said.filter { word in
            if let count = remaining[word], count > 0 { remaining[word] = count - 1; return false }
            return true
        }
        let cueWords: Set<String> = ["no", "nope", "wait", "sorry", "scratch", "sketch", "mean", "rather", "correction"]
        let connective: Set<String> = cueWords.union(["actually", "that", "make", "it", "i", "and", "so", "oh", "um", "uh", "umm", "uhh", "er", "hmm"])
        if removed.contains(where: cueWords.contains), removed.allSatisfy(connective.contains) { return false }
        // Self-corrections and fillers remove words, but never most of a sentence.
        guard Double(kept.count) >= Double(said.count) * 0.4 else { return false }
        guard kept.count <= said.count + 2 else { return false }
        // Every word in the result must have been spoken, apart from numbers the model wrote as digits.
        let vocabulary = Set(said)
        let introduced = kept.filter { !vocabulary.contains($0) && !$0.contains(where: \.isNumber) }
        // Short sentences may introduce nothing; long ones get a small margin for spelling and contractions.
        return introduced.count <= Int(Double(kept.count) * 0.1)
    }
    /// Removes wrapping quotes or a leading label the model sometimes adds ("Cleaned text: …").
    public static func unwrap(_ output: String) -> String {
        var text = output.trimmingCharacters(in: .whitespacesAndNewlines)
        if let colon = text.range(of: ":"), text[..<colon.lowerBound].lowercased().contains("text"), text.distance(from: text.startIndex, to: colon.lowerBound) < 24 {
            text = String(text[colon.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        for (open, close) in [("\"", "\""), ("“", "”"), ("'", "'")] where text.count > 1 && text.hasPrefix(open) && text.hasSuffix(close) {
            text = String(text.dropFirst().dropLast())
        }
        return text
    }
    private static func words(_ text: String) -> [String] {
        text.lowercased()
            .split { !($0.isLetter || $0.isNumber || $0 == "'" || $0 == "’") }
            .map { $0.replacingOccurrences(of: "’", with: "'") }
    }
}
