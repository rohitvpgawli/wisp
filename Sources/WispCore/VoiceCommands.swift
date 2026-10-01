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
}
