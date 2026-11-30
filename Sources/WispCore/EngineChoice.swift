import Foundation

/// Which recognizer's words become the sentence. Apple's recognizer streams the live text and finds the pauses;
/// when the Accurate model (Parakeet) is installed it re-reads each finished sentence, and its words win unless
/// there is a reason to distrust them. Apple's words are the fallback, so turning it on can never lose a sentence.
public enum EngineChoice {
    /// Languages Parakeet v3 transcribes (25 European languages). Others, such as Hindi or `mul-IN`, stay with Apple.
    public static let languages: Set<String> = ["bg", "hr", "cs", "da", "nl", "en", "et", "fi", "fr", "de", "el", "hu", "it",
                                                "lv", "lt", "mt", "pl", "pt", "ro", "sk", "sl", "es", "sv", "ru", "uk"]
    /// A short reading Parakeet isn't sure of is noise, like the silence after the last sentence. Its scores run higher
    /// than Apple's (whose bar is 0.4 for up to two words), so the bar is higher too. Tuned on `scripts/eval.py --engine compare`.
    public static let noiseConfidence = 0.7
    public static let noiseWords = 3
    /// Above this Parakeet's reading wins even where it disagrees with Apple's. Good readings in Diagnostics ran 0.89–0.98.
    public static let sureConfidence = 0.85

    /// The share of Parakeet's words that Apple's reading also has, ignoring case and punctuation.
    public static func agreement(accurate: String, apple: String) -> Double {
        func words(_ text: String) -> [String] {
            text.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "'" && $0 != "’" }).map(String.init)
        }
        let theirs = words(accurate), ours = Set(words(apple))
        guard !theirs.isEmpty else { return 1 }
        return Double(theirs.filter(ours.contains).count) / Double(theirs.count)
    }

    /// Whether Parakeet should read a sentence in this language (BCP-47, e.g. "en-US").
    public static func supports(locale: String) -> Bool {
        guard let code = locale.split(whereSeparator: { $0 == "-" || $0 == "_" }).first?.lowercased() else { return false }
        return languages.contains(code) && !locale.lowercased().hasPrefix("mul")
    }

    public enum Source: String { case apple, accurate }

    /// The sentence to use. `accurate` is nil when Parakeet wasn't asked or didn't answer in time.
    public static func pick(apple: String, accurate: String?, confidence: Double) -> (text: String, source: Source) {
        guard let accurate else { return (apple, .apple) }
        let cleaned = withoutFillers(accurate)
        let words = Usage.wordCount(cleaned), appleWords = Usage.wordCount(apple)
        if words == 0 { return (apple, .apple) }
        if words <= noiseWords && confidence < noiseConfidence { return (apple, .apple) }
        // Parakeet has dropped a whole clause on a long piece; never trade Apple's words for a much shorter reading.
        if appleWords >= 4 && words * 2 < appleWords { return (apple, .apple) }
        // A reading that mostly disagrees with Apple's, or runs much longer, is Parakeet making words out of noise
        // ("Yeah, she's so cool, no?" read as "Yeah the copy ignore at least so cool no other separate", 0.76) unless it's sure.
        if appleWords > 0 && confidence < sureConfidence
            && (agreement(accurate: cleaned, apple: apple) < 0.5 || Double(words) > Double(appleWords) * 1.5 + 2) { return (apple, .apple) }
        // Apple's later sentences begin with a space; keep it so joining behaves the same.
        let lead = String(apple.prefix(while: \.isWhitespace))
        return (lead + cleaned, .accurate)
    }

    /// Apple's recognizer drops "um" and "uh" itself, so every cleanup level was built on text without them.
    /// Parakeet keeps them; take them out, with the comma that often follows.
    public static func withoutFillers(_ text: String) -> String {
        // A sentence that began with a filler mid-text starts with a capital: "Good. Uh grab coffee" → "Good. Grab coffee".
        var result = text
        let opening = try! NSRegularExpression(pattern: "([.!?]\\s+)" + Fillers.pattern.replacingOccurrences(of: "(?i)", with: "(?i:") + ")[,\\s]+([a-z])")
        for match in opening.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            guard let whole = Range(match.range, in: result), let end = Range(match.range(at: 1), in: text), let letter = Range(match.range(at: 2), in: text) else { continue }
            result.replaceSubrange(whole, with: text[end] + text[letter].uppercased())
        }
        result = result.replacingOccurrences(of: Fillers.pattern + ",?", with: "", options: .regularExpression)
        result = result.replacingOccurrences(of: " {2,}", with: " ", options: .regularExpression)
            .replacingOccurrences(of: " ([,.!?])", with: "$1", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        // A sentence that began with a filler starts with a capital again.
        if let first = result.first, first.isLowercase, let original = text.trimmingCharacters(in: .whitespaces).first, original.isLetter,
           text.trimmingCharacters(in: .whitespaces).range(of: "^" + Fillers.pattern, options: .regularExpression) != nil {
            result = first.uppercased() + result.dropFirst()
        }
        return result
    }
}

// MARK: Meetings and imported recordings

extension EngineChoice {
    /// A word Parakeet heard, with its time in the recording and its confidence.
    public struct Word: Equatable, Sendable {
        public var text: String
        public var start: Double
        public var end: Double
        public var confidence: Double
        public init(text: String, start: Double, end: Double, confidence: Double) {
            self.text = text; self.start = start; self.end = end; self.confidence = confidence
        }
    }

    /// A pause this long ends a transcript line even without a full stop, so the other side's words can fall between.
    public static let lineGap = 1.2

    /// How far apart the same word can be on both sides and still be the microphone hearing the speakers. Both sides are
    /// misheard differently, so it allows for a word recognized a little earlier or later (seen live: 0.7–1.0 s).
    public static let echoWindow = 1.5

    /// Parakeet's reading of one side of a recording as transcript lines: one per sentence (or per stretch of speech
    /// between pauses), fillers out, and short unsure lines left out as noise, like a cough.
    /// `echoOf` is the other side's words: a line is the microphone hearing them through the speakers when most of its
    /// words (60%) were said there at the same moment (`echoWindow`). A reply comes after the other side stops, so it stays.
    public static func lines(_ words: [Word], speaker: MeetingNotes.Speaker, echoOf other: [Word] = []) -> [MeetingNotes.Line] {
        var lines: [MeetingNotes.Line] = []
        var current: [Word] = []
        let theirs = other.map { (word: MeetingNotes.normalized($0.text).joined(), start: $0.start) }
        func echoed(_ word: Word) -> Bool {
            let text = MeetingNotes.normalized(word.text).joined()
            return !text.isEmpty && theirs.contains { $0.word == text && abs($0.start - word.start) <= echoWindow }
        }
        func close() {
            defer { current = [] }
            guard let first = current.first else { return }
            if !theirs.isEmpty, Double(current.filter(echoed).count) / Double(current.count) >= 0.6 { return }
            let text = withoutFillers(current.map(\.text).joined(separator: " "))
            let count = Usage.wordCount(text)
            let confidence = current.map(\.confidence).reduce(0, +) / Double(current.count)
            guard count > 0, !(count <= noiseWords && confidence < noiseConfidence) else { return }
            lines.append(MeetingNotes.Line(speaker: speaker, start: first.start, text: text))
        }
        for word in words {
            if let last = current.last, word.start - last.end >= lineGap { close() }
            current.append(word)
            if let mark = word.text.last, ".?!".contains(mark) { close() }
        }
        close()
        return lines
    }

    /// One side of a meeting: Parakeet's lines, unless it heard under half as many words as Apple did there
    /// (it once dropped a whole clause), or nothing at all.
    public static func side(apple: [MeetingNotes.Line], accurate: [MeetingNotes.Line]?) -> (lines: [MeetingNotes.Line], source: Source) {
        guard let accurate, !accurate.isEmpty else { return (apple, .apple) }
        let appleWords = apple.reduce(0) { $0 + Usage.wordCount($1.text) }
        let accurateWords = accurate.reduce(0) { $0 + Usage.wordCount($1.text) }
        if appleWords >= 8 && accurateWords * 2 < appleWords { return (apple, .apple) }
        return (accurate, .accurate)
    }
}
