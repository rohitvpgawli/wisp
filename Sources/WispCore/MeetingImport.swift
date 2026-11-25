import Foundation

/// Notes from a recording made elsewhere (Voice Memos, a Zoom or Meet file): which files Wisp takes, what it attaches,
/// and how far along it is.
public enum MeetingImport {
    /// Audio and video files AVFoundation reads; for video, only the sound is used.
    public static let extensions: Set<String> = ["m4a", "mp3", "wav", "aac", "aif", "aiff", "caf", "flac", "mp4", "m4v", "mov", "3gp"]
    /// Recordings up to this size are attached as they are; larger ones as a compact copy, so the note stays quick to sync.
    public static let attachLimit: Int64 = 50_000_000

    public enum Attachment: Equatable, Sendable { case original, compactCopy }

    public static func accepts(_ fileName: String) -> Bool {
        extensions.contains((fileName as NSString).pathExtension.lowercased())
    }

    public static func attachment(size: Int64) -> Attachment { size <= attachLimit ? .original : .compactCopy }

    /// Whole-number progress for "Transcribing… 42%". Reading the file is the first tenth, transcribing the rest,
    /// and it never says 100 before the notes are written.
    public static func percent(read: Double, transcribed: Double, duration: Double) -> Int {
        guard duration > 0 else { return 0 }
        let read = min(max(read / duration, 0), 1), transcribed = min(max(transcribed / duration, 0), 1)
        return min(99, Int((read * 0.1 + transcribed * 0.9) * 100))
    }

    /// The topic for the note's title when Apple Intelligence doesn't give one: the file's name, as the person named it.
    public static func topic(fileName: String) -> String {
        let base = fileName.lastIndex(of: ".").map { String(fileName[..<$0]) } ?? fileName
        let name = base.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "Recording" : name
    }

    /// Opens the draft: where it came from, and how speakers are (or aren't) marked in the transcript.
    public static func notice(fileName: String, voices: Bool = false) -> String {
        voices ? "Made from “\(fileName)”. Voices are told apart by how they sound, as Speaker 1, Speaker 2 and so on. Rename them to who they are."
               : "Made from “\(fileName)”. One recording can’t tell voices apart, so the transcript isn’t split by speaker."
    }
}
