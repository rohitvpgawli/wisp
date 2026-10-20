import Foundation

/// A meeting turned into notes: the transcript, what the on-device model made of it, and the Apple Notes page built from both.
public enum MeetingNotes {
    public enum Speaker: String, Sendable { case me = "You", them = "Others" }
    public struct Line: Equatable, Sendable {
        public var speaker: Speaker
        /// Seconds from the start of the meeting.
        public var start: Double
        public var text: String
        public init(speaker: Speaker, start: Double, text: String) { self.speaker = speaker; self.start = start; self.text = text }
    }
    public struct Notes: Equatable, Sendable {
        public var title: String
        public var summary: [String]
        public var decisions: [String]
        public var actions: [String]
        public init(title: String = "", summary: [String] = [], decisions: [String] = [], actions: [String] = []) {
            self.title = title; self.summary = summary; self.decisions = decisions; self.actions = actions
        }
        public var isEmpty: Bool { summary.isEmpty && decisions.isEmpty && actions.isEmpty }
    }

    /// In time order, with consecutive lines from the same speaker joined into paragraphs of about `maxWords`.
    /// One long stretch of speech (the recognizer can return minutes of it as a single phrase) is split between sentences.
    public static func merge(_ lines: [Line], maxWords: Int = 90) -> [Line] {
        var merged: [Line] = []
        for line in withoutEcho(lines).sorted(by: { $0.start < $1.start }) {
            for text in paragraphs(line.text, maxWords: maxWords) {
                if var last = merged.last, last.speaker == line.speaker, words(last.text) + words(text) <= maxWords {
                    last.text += " " + text
                    merged[merged.count - 1] = last
                } else {
                    merged.append(Line(speaker: line.speaker, start: line.start, text: text))
                }
            }
        }
        return merged
    }

    /// On a call through the Mac's speakers the microphone hears the other side too, so their words come back as "You"
    /// at the same moment. A "You" line is that echo when it starts while an "Others" line is being said (from 2 s before
    /// it to its estimated end) and at least 60% of its words are in that line. A line of one or two words ("No.") is an
    /// echo only when the other side said the same words within a second; otherwise it's a reply.
    public static func withoutEcho(_ lines: [Line]) -> [Line] {
        let others = lines.filter { $0.speaker == .them }
        guard !others.isEmpty else { return lines }
        return lines.filter { $0.speaker != .me || !isEcho($0, of: others) }
    }

    /// Whether a "You" line repeats one of these "Others" lines (see `withoutEcho`).
    public static func isEcho(_ line: Line, of others: [Line]) -> Bool {
        let mine = normalized(line.text)
        guard !mine.isEmpty else { return false }
        return others.contains { other in
            let theirs = normalized(other.text)
            if mine.count < 3 { return mine == theirs && abs(line.start - other.start) <= 1 }
            let end = other.start + 3 + 0.5 * Double(theirs.count)
            guard line.start >= other.start - 2, line.start <= end else { return false }
            let words = Set(theirs)
            return Double(mine.filter(words.contains).count) / Double(mine.count) >= 0.6
        }
    }

    /// Whether words still being recognized on the microphone are the other side's, heard through the speakers:
    /// most of them (60%) are in what the other side is saying now or just said.
    public static func echoes(_ live: String, of others: [String]) -> Bool {
        let mine = normalized(live)
        let words = Set(others.flatMap(normalized))
        guard !mine.isEmpty, !words.isEmpty else { return false }
        return Double(mine.filter(words.contains).count) / Double(mine.count) >= 0.6
    }

    /// Lowercased words without punctuation, with "1st" … "9th" read as words, for comparing two hearings of one sentence.
    public static func normalized(_ text: String) -> [String] {
        let ordinals = ["1st": "first", "2nd": "second", "3rd": "third", "4th": "fourth", "5th": "fifth", "6th": "sixth", "7th": "seventh", "8th": "eighth", "9th": "ninth"]
        return text.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "'" }).map { ordinals[String($0)] ?? String($0) }
    }

    /// Groups sentences into pieces of at most `maxWords` (a single longer sentence stays whole).
    static func paragraphs(_ text: String, maxWords: Int) -> [String] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        guard words(trimmed) > maxWords else { return [trimmed] }
        var sentences: [String] = []
        trimmed.enumerateSubstrings(in: trimmed.startIndex..., options: .bySentences) { sentence, _, _, _ in
            if let sentence = sentence?.trimmingCharacters(in: .whitespaces), !sentence.isEmpty { sentences.append(sentence) }
        }
        var pieces: [String] = []
        var current = ""
        for sentence in sentences {
            if !current.isEmpty, words(current) + words(sentence) > maxWords { pieces.append(current); current = "" }
            current += (current.isEmpty ? "" : " ") + sentence
        }
        if !current.isEmpty { pieces.append(current) }
        return pieces
    }

    /// One paragraph per line. Speakers are named only when both sides spoke.
    public static func transcript(_ lines: [Line]) -> [String] {
        let labeled = Set(lines.map(\.speaker)).count > 1
        return lines.map { labeled ? "\($0.speaker.rawValue): \($0.text)" : $0.text }
    }

    /// Pieces of at most about `words` words, split between paragraphs, so each fits the on-device model's context.
    public static func chunks(_ paragraphs: [String], words limit: Int) -> [String] {
        var chunks: [String] = []
        var current: [String] = []
        var count = 0
        for paragraph in paragraphs {
            let n = words(paragraph)
            if count + n > limit, !current.isEmpty {
                chunks.append(current.joined(separator: "\n")); current = []; count = 0
            }
            current.append(paragraph); count += n
        }
        if !current.isEmpty { chunks.append(current.joined(separator: "\n")) }
        return chunks
    }

    /// Reads the model's reply. Headings may be in any case, with or without a colon or `#`; bullets may be -, •, * or numbered.
    /// Lines before any heading count as summary, so a reply that ignores the format still keeps its content.
    public static func parse(_ reply: String) -> Notes {
        enum Section { case summary, decisions, actions }
        var notes = Notes()
        var section = Section.summary
        for raw in reply.components(separatedBy: .newlines) {
            var line = raw.trimmingCharacters(in: .whitespaces)
            line = line.replacingOccurrences(of: "**", with: "")
            while line.hasPrefix("#") { line.removeFirst() }
            line = line.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            let lower = line.lowercased()
            if lower.hasPrefix("title:") {
                notes.title = clean(String(line.dropFirst("title:".count)))
                continue
            }
            let heading = lower.trimmingCharacters(in: CharacterSet(charactersIn: ": "))
            if ["summary", "key points", "overview"].contains(heading) { section = .summary; continue }
            if ["decisions", "decisions made", "key decisions"].contains(heading) { section = .decisions; continue }
            if ["action items", "actions", "next steps", "to-dos", "todos", "follow-ups"].contains(heading) { section = .actions; continue }
            let item = clean(line)
            // "None", "No action items." and the like mean the section is empty.
            if item.isEmpty || isPlaceholder(item) { continue }
            switch section {
            case .summary: notes.summary.append(item)
            case .decisions: notes.decisions.append(item)
            case .actions: notes.actions.append(item)
            }
        }
        return notes
    }

    /// "Wisp-2026-10-11 15:41- Launch sync": sorts by date in Notes, and says where it came from.
    public static func title(topic: String, date: Date, timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        let topic = topic.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"."))).prefix(80)
        return "Wisp-\(formatter.string(from: date))- \(topic.isEmpty ? "Meeting" : String(topic))"
    }

    /// The note as plain text the person can correct before saving: an optional notice, the notes, then the transcript.
    public static func document(notes: Notes, transcript: [String], notice: String? = nil) -> String {
        var sections: [String] = []
        if let notice { sections.append(notice) }
        func list(_ heading: String, _ items: [String]) {
            guard !items.isEmpty else { return }
            sections.append(heading + "\n" + items.map { "- \($0)" }.joined(separator: "\n"))
        }
        list("Summary", notes.summary)
        list("Decisions", notes.decisions)
        list("Action items", notes.actions)
        if !transcript.isEmpty { sections.append("Transcript\n" + transcript.joined(separator: "\n\n")) }
        return sections.joined(separator: "\n\n")
    }

    static let headings: Set<String> = ["summary", "decisions", "action items", "transcript", "notes", "key points", "next steps"]

    /// Apple Notes HTML for a document as edited: known headings (or `#` lines) become headings, `- ` lines become lists,
    /// and "You:" / "Others:" are bold. Notes takes the note's title from the first line.
    public static func html(title: String, subtitle: String, document: String) -> String {
        var html = "<div><h1>\(escape(title))</h1></div><div>\(escape(subtitle))</div>"
        var inList = false
        func closeList() { if inList { html += "</ul>"; inList = false } }
        for raw in document.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { closeList(); continue }
            let bare = line.trimmingCharacters(in: CharacterSet(charactersIn: "#: ")).lowercased()
            if line.hasPrefix("#") || headings.contains(bare) {
                closeList()
                html += "<div><br></div><div><h2>\(escape(line.trimmingCharacters(in: CharacterSet(charactersIn: "# ")).trimmingCharacters(in: CharacterSet(charactersIn: ":"))))</h2></div>"
            } else if line.hasPrefix("- ") || line.hasPrefix("• ") {
                if !inList { html += "<ul>"; inList = true }
                html += "<li>\(escape(String(line.dropFirst(2))))</li>"
            } else {
                closeList()
                if let colon = line.firstIndex(of: ":"), [Speaker.me.rawValue, Speaker.them.rawValue].contains(String(line[..<colon])) {
                    html += "<div><b>\(escape(String(line[..<colon])))</b>\(escape(String(line[colon...])))</div><div><br></div>"
                } else {
                    html += "<div>\(escape(line))</div>"
                }
            }
        }
        closeList()
        return html
    }

    public static func words(_ text: String) -> Int { text.split(whereSeparator: \.isWhitespace).count }

    static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
    }

    static func isPlaceholder(_ item: String) -> Bool {
        let text = item.lowercased().trimmingCharacters(in: .punctuationCharacters.union(.whitespaces))
        if ["none", "n/a", "nothing"].contains(text) { return true }
        return text.hasPrefix("no ") && words(text) <= 6 && ["action", "decision", "item", "follow", "task"].contains { text.contains($0) }
    }

    /// Drops bullets, numbering and wrapping quotes.
    static func clean(_ line: String) -> String {
        var text = line.trimmingCharacters(in: .whitespaces)
        for bullet in ["- ", "• ", "* ", "– "] where text.hasPrefix(bullet) { text.removeFirst(bullet.count) }
        if let match = text.range(of: #"^\d{1,2}[.)]\s+"#, options: .regularExpression) { text.removeSubrange(match) }
        if text.hasPrefix("[ ] ") { text.removeFirst(4) }
        text = text.trimmingCharacters(in: .whitespaces)
        if text.count > 1, text.hasPrefix("\""), text.hasSuffix("\"") { text = String(text.dropFirst().dropLast()) }
        return text
    }
}
