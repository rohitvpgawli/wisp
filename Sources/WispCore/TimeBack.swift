import Foundation

/// Turns Analytics counts into everyday terms: what the time saved could have been spent on,
/// how the words dictated compare with well-known books, and what a year at this pace adds up to.
/// Durations and word counts are widely cited figures, rounded; the page says "about".
public enum TimeBack {
    public struct Activity: Equatable {
        /// Plural label shown under a count ("power naps"); `one` when the count is 1.
        public let many: String
        public let one: String
        public let minutes: Double
        /// SF Symbol name.
        public let symbol: String
        public init(_ one: String, _ many: String, minutes: Double, symbol: String) {
            self.one = one; self.many = many; self.minutes = minutes; self.symbol = symbol
        }
        public func label(_ count: Int) -> String { count == 1 ? one : many }
    }

    /// Shortest first.
    public static let activities: [Activity] = [
        .init("pour-over coffee", "pour-over coffees", minutes: 4, symbol: "cup.and.saucer.fill"),
        .init("10-minute meditation", "10-minute meditations", minutes: 10, symbol: "leaf.fill"),
        .init("power nap", "power naps", minutes: 20, symbol: "moon.zzz.fill"),
        .init("sitcom episode", "sitcom episodes", minutes: 22, symbol: "tv.fill"),
        .init("5K run", "5K runs", minutes: 35, symbol: "figure.run"),
        .init("album, start to finish", "albums, start to finish", minutes: 45, symbol: "music.note"),
        .init("yoga class", "yoga classes", minutes: 60, symbol: "figure.mind.and.body"),
        .init("flight from London to Paris", "flights from London to Paris", minutes: 75, symbol: "airplane"),
        .init("feature film", "feature films", minutes: 120, symbol: "film.fill"),
        .init("novel, cover to cover", "novels, cover to cover", minutes: 360, symbol: "book.fill"),
        .init("flight from New York to London", "flights from New York to London", minutes: 420, symbol: "globe.europe.africa.fill"),
        .init("workday", "workdays", minutes: 480, symbol: "briefcase.fill"),
        .init("Lord of the Rings marathon", "Lord of the Rings marathons", minutes: 558, symbol: "mountain.2.fill"),
        .init("long weekend away", "long weekends away", minutes: 72 * 60, symbol: "beach.umbrella.fill"),
    ]

    public struct Idea: Equatable {
        public let activity: Activity
        public let count: Int
        public var label: String { activity.label(count) }
    }

    /// Up to `limit` things the saved time would pay for, shortest first. Prefers activities that fit a few
    /// times over (3 naps reads better than 41 coffees or 0.2 films). Empty under the shortest activity.
    public static func ideas(for seconds: Double, limit: Int = 3) -> [Idea] {
        let minutes = seconds / 60
        let fitting = activities.compactMap { activity -> Idea? in
            let count = Int((minutes / activity.minutes).rounded(.down))
            return count >= 1 ? Idea(activity: activity, count: count) : nil
        }
        let ranked = fitting.sorted { abs(log(Double($0.count)) - log(3)) < abs(log(Double($1.count)) - log(3)) }
        return Array(ranked.prefix(limit)).sorted { $0.activity.minutes < $1.activity.minutes }
    }

    public struct Goal: Equatable {
        public let activity: Activity
        /// How many of it the goal is (1 unless every activity already fits).
        public let count: Int
        public let secondsToGo: Double
        public let progress: Double
    }

    /// The next thing the saved time hasn't reached: the shortest activity it doesn't yet cover,
    /// or one more of the longest once it covers them all.
    public static func nextGoal(after seconds: Double) -> Goal {
        let minutes = max(0, seconds / 60)
        if let next = activities.first(where: { $0.minutes > minutes }) {
            return Goal(activity: next, count: 1, secondsToGo: (next.minutes - minutes) * 60, progress: minutes / next.minutes)
        }
        let longest = activities[activities.count - 1]
        let count = Int((minutes / longest.minutes).rounded(.down)) + 1
        let target = Double(count) * longest.minutes
        return Goal(activity: longest, count: count, secondsToGo: (target - minutes) * 60, progress: minutes / target)
    }

    public struct Book: Equatable {
        public let title: String
        public let words: Int
    }

    /// Commonly cited word counts, shortest first.
    public static let books: [Book] = [
        .init(title: "the Gettysburg Address", words: 272),
        .init(title: "a college application essay", words: 650),
        .init(title: "The Old Man and the Sea", words: 26_601),
        .init(title: "The Great Gatsby", words: 47_094),
        .init(title: "Harry Potter and the Philosopher's Stone", words: 76_944),
        .init(title: "Nineteen Eighty-Four", words: 88_942),
        .init(title: "Moby-Dick", words: 206_052),
        .init(title: "War and Peace", words: 587_287),
    ]

    public struct Shelf: Equatable {
        /// The longest book the words already outrun, and how many times over.
        public let passed: Book?
        public let times: Int
        /// The next one to reach, and how far along the words are (0–1). Nil past the longest book.
        public let next: Book?
        public let progress: Double
    }

    public static func shelf(words: Int) -> Shelf {
        let passed = books.last { $0.words <= words }
        let next = books.first { $0.words > words }
        return Shelf(passed: passed, times: passed.map { words / $0.words } ?? 0,
                     next: next, progress: next.map { Double(words) / Double($0.words) } ?? 1)
    }

    /// A typing-test "word" is five keystrokes, space included.
    public static let keystrokesPerWord = 5
    public static func keystrokes(words: Int) -> Int { words * keystrokesPerWord }

    /// Speaking pace in familiar terms. Audiobooks are usually narrated at 150–160 words a minute.
    public static func paceLikeness(_ wordsPerMinute: Double) -> String {
        switch wordsPerMinute {
        case ..<110: return "Calm and deliberate, like a bedtime story"
        case ..<140: return "An easy conversational pace"
        case ..<175: return "Right about an audiobook narrator's pace"
        case ..<210: return "Quick, like a radio host"
        default: return "Auctioneer territory"
        }
    }

    /// Seconds a year at the average daily rate since the first dictation, or nil with under a week of history
    /// (a single busy day would project nonsense).
    public static func perYear(secondsSaved: Double, daysTracked: Int) -> Double? {
        guard daysTracked >= 7 else { return nil }
        return secondsSaved / Double(daysTracked) * 365
    }
}
