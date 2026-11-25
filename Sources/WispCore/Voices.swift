import Foundation

/// Tells apart the people on one side of a meeting (the other side of a call, or everyone in an imported recording):
/// speaker turns found in that side's recording (`Turn`, from the diarization model) are matched to its transcript lines
/// by time, and the voices are numbered in the order they first speak.
public enum Voices {
    /// A stretch of the recording one voice speaks in; `voice` is the model's own name for it.
    public struct Turn: Equatable, Sendable {
        public var voice: String
        public var start: Double
        public var end: Double
        public init(voice: String, start: Double, end: Double) { self.voice = voice; self.start = start; self.end = end }
    }

    /// A voice with at most this many words in all is a misheard stretch (a cough, a laugh, the end of someone's line),
    /// not a person: its lines go to the voice speaking just before.
    public static let minimumWords = 4

    /// `side`'s lines with `voice` set, when two or more voices spoke; otherwise unchanged, so one person stays "Others"
    /// (or unlabeled, for an import). Each line goes to the voice heard most during it; its end is estimated from its
    /// words (about 0.4 s each), never past the next line's start. With no overlap, the nearest turn.
    public static func label(_ lines: [MeetingNotes.Line], side: MeetingNotes.Speaker, turns: [Turn]) -> [MeetingNotes.Line] {
        let turns = turns.filter { $0.end > $0.start }
        guard !turns.isEmpty else { return lines }
        let order = lines.indices.filter { lines[$0].speaker == side }.sorted { lines[$0].start < lines[$1].start }
        var picked: [Int: String] = [:]
        for (n, i) in order.enumerated() {
            let line = lines[i]
            var end = line.start + 0.6 + 0.4 * Double(MeetingNotes.words(line.text))
            if n + 1 < order.count { end = min(end, max(line.start + 0.3, lines[order[n + 1]].start)) }
            picked[i] = voice(from: line.start, to: end, in: turns)
        }
        var words: [String: Int] = [:]
        for i in order { words[picked[i]!, default: 0] += MeetingNotes.words(lines[i].text) }
        var previous: String?
        for i in order {
            if words[picked[i]!]! <= minimumWords, let previous { picked[i] = previous }
            if words[picked[i]!]! > minimumWords { previous = picked[i] }
        }
        // A short voice before anyone else: give it to whoever speaks next.
        var next: String?
        for i in order.reversed() {
            if words[picked[i]!]! <= minimumWords, let next { picked[i] = next } else { next = picked[i] }
        }
        var numbers: [String: Int] = [:]
        for i in order where numbers[picked[i]!] == nil { numbers[picked[i]!] = numbers.count + 1 }
        guard numbers.count >= 2 else { return lines }
        var labeled = lines
        for i in order { labeled[i].voice = numbers[picked[i]!] }
        return labeled
    }

    static func voice(from start: Double, to end: Double, in turns: [Turn]) -> String {
        var heard: [String: Double] = [:]
        for turn in turns {
            let overlap = min(end, turn.end) - max(start, turn.start)
            if overlap > 0 { heard[turn.voice, default: 0] += overlap }
        }
        if let most = heard.max(by: { $0.value < $1.value || ($0.value == $1.value && $0.key > $1.key) }) { return most.key }
        func gap(_ turn: Turn) -> Double { turn.end < start ? start - turn.end : turn.start - end }
        return turns.min { gap($0) < gap($1) }!.voice
    }
}
