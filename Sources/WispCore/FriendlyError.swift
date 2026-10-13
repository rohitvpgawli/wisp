import Foundation

/// Turns what frameworks report ("RecogRejected", "Error Domain=… Code=-10868") into a sentence a person can act on.
/// Messages Wisp wrote itself pass through unchanged.
public enum FriendlyError {
    public static func message(_ raw: String) -> String {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = text.lowercased()
        if lower.isEmpty { return "Something went wrong. Try again." }
        if lower.contains("recogrejected") || lower.contains("kafassistanterrordomain") || lower.contains("speech service") {
            return "Apple’s speech service was busy. Try again in a moment."
        }
        if lower.contains("-1743") || lower.contains("not authorized to send apple events") {
            return "Wisp isn’t allowed to use Notes. Turn it on in System Settings → Privacy & Security → Automation."
        }
        if lower.contains("-600") || lower.contains("application isn’t running") || lower.contains("application isn't running") {
            return "Notes didn’t open in time. Try saving again."
        }
        if lower.contains("-10868") || lower.contains("-10875") || lower.contains("-10851") || lower.contains("coreaudio") || lower.contains("core audio") {
            return "The audio device couldn’t start. Check your sound settings and try again."
        }
        if lower.contains("error domain=") || lower.contains("operation couldn’t be completed") || lower.contains("operation couldn't be completed") {
            return "Something went wrong. Try again."
        }
        return text
    }
}
