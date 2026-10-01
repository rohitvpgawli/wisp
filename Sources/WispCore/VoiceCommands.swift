import Foundation

/// Whole-utterance voice commands. Deliberately few, so ordinary speech is never mistaken for one.
public enum VoiceCommands {
    /// "Sketch that" is how the recognizer often hears "scratch that".
    private static let undo: Set<String> = ["scratch that", "sketch that", "delete that", "undo that"]
    /// "Scratch that" on its own (any case, punctuation, or a trailing "please") removes the last inserted sentence.
    public static func isUndo(_ text: String) -> Bool {
        var phrase = text.lowercased().filter { $0.isLetter || $0 == " " }.split(separator: " ").joined(separator: " ")
        if phrase.hasSuffix(" please") { phrase.removeLast(" please".count) }
        return undo.contains(phrase)
    }

    private static let cue = "(?:scratch|sketch|delete) that"
    private static let standalone = try! NSRegularExpression(pattern: "(?i)^(?:no,?\\s*|actually,?\\s*)?" + cue + "[.!?]?$")
    private static let trailing = try! NSRegularExpression(pattern: "(?i)[,;]\\s*(?:no,?\\s*|actually,?\\s*)?" + cue + "[.!?]?$")

    /// Drops what "scratch that" takes back within one dictation: a sentence ending in it ("Ship it Monday,
    /// scratch that."), or the sentence before it when said on its own ("Ship it Monday. Scratch that.").
    public static func applyScratch(_ text: String) -> String {
        var kept: [String] = []
        for sentence in sentences(text) {
            let trimmed = sentence.trimmingCharacters(in: .whitespaces)
            let range = NSRange(trimmed.startIndex..., in: trimmed)
            if standalone.firstMatch(in: trimmed, range: range) != nil { if !kept.isEmpty { kept.removeLast() }; continue }
            if trailing.firstMatch(in: trimmed, range: range) != nil { continue }
            kept.append(trimmed)
        }
        return kept.joined(separator: " ")
    }
    /// Sentences, keeping their end punctuation.
    static func sentences(_ text: String) -> [String] {
        var result: [String] = [], current = ""
        for character in text {
            current.append(character)
            if ".!?".contains(character) { result.append(current); current = "" }
        }
        if !current.trimmingCharacters(in: .whitespaces).isEmpty { result.append(current) }
        return result
    }
}
