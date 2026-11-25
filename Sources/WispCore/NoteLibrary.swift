import Foundation

/// A meeting note kept in Wisp (the Notes tab) rather than in Apple Notes: the reviewed document, when and where it
/// happened, and the recording beside it in its own folder.
public struct SavedNote: Codable, Equatable, Identifiable, Sendable {
    /// The note's folder name, `yyyy-MM-dd HH.mm.ss`, unique per meeting.
    public var id: String
    public var title: String
    public var startedAt: Date
    public var duration: TimeInterval
    /// Where the meeting happened: "Google Meet", "Zoom", "Desktop", or "Imported recording".
    public var source: String
    public var document: String
    /// Recording files in the note's folder.
    public var audio: [String]
    public var savedAt: Date
    public init(id: String, title: String, startedAt: Date, duration: TimeInterval, source: String, document: String, audio: [String], savedAt: Date) {
        self.id = id; self.title = title; self.startedAt = startedAt; self.duration = duration
        self.source = source; self.document = document; self.audio = audio; self.savedAt = savedAt
    }
}

/// Where reviewed notes go: Wisp's own Notes tab (the default, so Apple Notes doesn't fill up) or Apple Notes.
public enum NotesDestination: String, CaseIterable, Sendable {
    case wisp, appleNotes
    public var name: String { self == .wisp ? "Wisp" : "Apple Notes" }
}

public enum NoteLibrary {
    /// A meeting with no call app seen: it was on this Mac (a desktop app, or in the room).
    public static let desktop = "Desktop"
    public static let imported = "Imported recording"

    /// The source shown on a note: the call that was seen, else an import, else "Desktop".
    public static func source(call: String?, imported isImport: Bool) -> String {
        if isImport { return imported }
        let call = call?.trimmingCharacters(in: .whitespaces) ?? ""
        return call.isEmpty ? desktop : call
    }

    /// Newest meeting first.
    public static func sorted(_ notes: [SavedNote]) -> [SavedNote] {
        notes.sorted { $0.startedAt == $1.startedAt ? $0.id > $1.id : $0.startedAt > $1.startedAt }
    }

    /// Notes whose title, source or text contain every word of the query, ignoring case and accents.
    public static func search(_ notes: [SavedNote], _ query: String) -> [SavedNote] {
        let words = query.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return notes }
        return notes.filter { note in
            let text = note.title + "\n" + note.source + "\n" + note.document
            return words.allSatisfy { text.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        }
    }

    /// One line for the list: the first summary point, or the first line that isn't a heading.
    public static func preview(_ document: String) -> String {
        for raw in document.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            let bare = line.trimmingCharacters(in: CharacterSet(charactersIn: "#: ")).lowercased()
            if line.hasPrefix("#") || MeetingNotes.headings.contains(bare) { continue }
            var text = line
            for bullet in ["- ", "• "] where text.hasPrefix(bullet) { text.removeFirst(bullet.count) }
            return text
        }
        return ""
    }

    /// A document's parts for display: headings, bullet points, speaker turns ("You: …") and plain paragraphs.
    public enum Block: Equatable, Sendable {
        case heading(String)
        case bullet(String)
        case turn(speaker: String, text: String)
        case paragraph(String)
    }

    public static func blocks(_ document: String) -> [Block] {
        document.components(separatedBy: .newlines).compactMap { raw in
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { return nil }
            let bare = line.trimmingCharacters(in: CharacterSet(charactersIn: "#: ")).lowercased()
            if line.hasPrefix("#") || MeetingNotes.headings.contains(bare) {
                return .heading(line.trimmingCharacters(in: CharacterSet(charactersIn: "# ")).trimmingCharacters(in: CharacterSet(charactersIn: ":")))
            }
            if line.hasPrefix("- ") || line.hasPrefix("• ") { return .bullet(String(line.dropFirst(2))) }
            if let colon = line.firstIndex(of: ":"), MeetingNotes.isSpeakerName(String(line[..<colon])) {
                return .turn(speaker: String(line[..<colon]), text: String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces))
            }
            return .paragraph(line)
        }
    }
}
