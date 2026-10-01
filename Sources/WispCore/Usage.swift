import Foundation

/// One day's dictation totals. Counts only — never any text — so it can outlive history.
public struct DayUsage: Codable, Equatable {
    /// Local calendar day, "yyyy-MM-dd".
    public var day: String
    public var words = 0
    public var dictations = 0
    /// Time actually spent speaking, measured per sentence (thinking pauses excluded).
    public var speakingSeconds = 0.0
    /// Words covered by `speakingSeconds`; entries backfilled from older history have no timing.
    public var timedWords = 0
    /// Things Wisp fixed: fillers and stutters removed, corrections resolved, names and numbers corrected.
    /// Optional so days saved before this existed still decode.
    public var fixes: Int?
    public init(day: String) { self.day = day }
}

public enum Usage {
    /// Average typing speed used for "time saved". A widely cited figure for adults typing on a keyboard.
    public static let typingWordsPerMinute = 40.0
    /// Assumed speaking pace for words recorded before timing existed.
    public static let assumedSpeakingWordsPerMinute = 150.0

    public static func wordCount(_ text: String) -> Int {
        text.split(whereSeparator: { $0.isWhitespace }).filter { $0.contains { $0.isLetter || $0.isNumber } }.count
    }
    public static func dayKey(_ date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// Adds a sentence (or a whole dictation) to the day it happened.
    public static func add(words: Int, speakingSeconds: Double?, newDictation: Bool, fixes: Int = 0, on date: Date, to days: inout [DayUsage], calendar: Calendar = .current) {
        let key = dayKey(date, calendar: calendar)
        let index = days.firstIndex { $0.day == key } ?? { days.append(DayUsage(day: key)); return days.count - 1 }()
        days[index].words += words
        if newDictation { days[index].dictations += 1 }
        if fixes != 0 { days[index].fixes = max(0, (days[index].fixes ?? 0) + fixes) }
        if let seconds = speakingSeconds, seconds > 0 {
            days[index].speakingSeconds += seconds
            days[index].timedWords += words
        }
    }

    public struct Summary: Equatable {
        public var words = 0
        public var dictations = 0
        public var speakingSeconds = 0.0
        public var timedWords = 0
        public var fixes = 0
        public init(words: Int = 0, dictations: Int = 0, speakingSeconds: Double = 0, timedWords: Int = 0, fixes: Int = 0) {
            self.words = words; self.dictations = dictations; self.speakingSeconds = speakingSeconds; self.timedWords = timedWords; self.fixes = fixes
        }
        /// Seconds of typing avoided: what the words would take at typing speed, minus the time spent saying them.
        public var secondsSaved: Double {
            let untimed = Double(words - timedWords) / assumedSpeakingWordsPerMinute * 60
            return max(0, Double(words) / typingWordsPerMinute * 60 - speakingSeconds - untimed)
        }
        /// Measured words per minute, or nil until there is enough timed speech to be meaningful.
        public var speakingPace: Double? {
            guard speakingSeconds >= 20, timedWords >= 20 else { return nil }
            return Double(timedWords) / (speakingSeconds / 60)
        }
        public var timesFasterThanTyping: Double? { speakingPace.map { $0 / typingWordsPerMinute } }
    }

    /// Totals for the `count` days ending today (all time when `count` is nil).
    public static func summary(_ days: [DayUsage], lastDays count: Int?, today: Date = Date(), calendar: Calendar = .current) -> Summary {
        let keys = count.map { Set(dayKeys(endingAt: today, count: $0, calendar: calendar)) }
        return days.filter { keys?.contains($0.day) ?? true }.reduce(into: Summary()) { total, day in
            total.words += day.words; total.dictations += day.dictations
            total.speakingSeconds += day.speakingSeconds; total.timedWords += day.timedWords; total.fixes += day.fixes ?? 0
        }
    }
    /// Words for each of the `count` days ending today, oldest first, with zero for quiet days.
    public static func dailyWords(_ days: [DayUsage], count: Int, today: Date = Date(), calendar: Calendar = .current) -> [(day: String, words: Int)] {
        let byDay = Dictionary(days.map { ($0.day, $0.words) }, uniquingKeysWith: +)
        return dayKeys(endingAt: today, count: count, calendar: calendar).map { ($0, byDay[$0] ?? 0) }
    }
    /// Consecutive days with dictation, counting back from today (or yesterday, so an unused morning doesn't break it).
    public static func streak(_ days: [DayUsage], today: Date = Date(), calendar: Calendar = .current) -> Int {
        let active = Set(days.filter { $0.words > 0 }.map(\.day))
        var date = today
        if !active.contains(dayKey(date, calendar: calendar)) { date = calendar.date(byAdding: .day, value: -1, to: date) ?? date }
        var run = 0
        while active.contains(dayKey(date, calendar: calendar)) {
            run += 1
            date = calendar.date(byAdding: .day, value: -1, to: date) ?? date
        }
        return run
    }
    /// Days since the first recorded dictation, inclusive (at least 1).
    public static func daysTracked(_ days: [DayUsage], today: Date = Date(), calendar: Calendar = .current) -> Int {
        guard let first = days.map(\.day).min(), let start = parse(first, calendar: calendar) else { return 1 }
        return max(1, (calendar.dateComponents([.day], from: calendar.startOfDay(for: start), to: calendar.startOfDay(for: today)).day ?? 0) + 1)
    }
    public static func dayKeys(endingAt today: Date, count: Int, calendar: Calendar = .current) -> [String] {
        (0..<count).reversed().compactMap { offset in calendar.date(byAdding: .day, value: -offset, to: today).map { dayKey($0, calendar: calendar) } }
    }
    public static func parse(_ key: String, calendar: Calendar = .current) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }
}
