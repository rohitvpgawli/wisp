import XCTest
@testable import WispCore
final class UsageTests: XCTestCase {
    var calendar: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()
    lazy var today = calendar.date(from: DateComponents(year: 2026, month: 9, day: 30, hour: 12))!
    func daysAgo(_ n: Int) -> Date { calendar.date(byAdding: .day, value: -n, to: today)! }
    func sample() -> [DayUsage] {
        var usage: [DayUsage] = []
        Usage.add(words: 150, speakingSeconds: 60, newDictation: true, on: today, to: &usage, calendar: calendar)
        Usage.add(words: 50, speakingSeconds: 20, newDictation: false, on: today, to: &usage, calendar: calendar)
        Usage.add(words: 100, speakingSeconds: nil, newDictation: true, on: daysAgo(1), to: &usage, calendar: calendar)
        Usage.add(words: 80, speakingSeconds: 30, newDictation: true, on: daysAgo(10), to: &usage, calendar: calendar)
        return usage
    }
    func testTimeSavedSubtractsSpeakingTime() {
        // 300 words typed at 40 wpm = 450 s; spoken 80 s measured + 100 untimed words at 150 wpm (40 s).
        XCTAssertEqual(Usage.summary(sample(), lastDays: 7, today: today, calendar: calendar).secondsSaved, 330, accuracy: 0.5)
    }
    func testPaceUsesTimedSpeechOnly() {
        XCTAssertEqual(Usage.summary(sample(), lastDays: 7, today: today, calendar: calendar).speakingPace ?? 0, 150, accuracy: 0.5)
    }
    func testDailySeriesFillsGaps() {
        XCTAssertEqual(Usage.dailyWords(sample(), count: 3, today: today, calendar: calendar).map(\.words), [0, 100, 200])
    }
    func testStreak() { XCTAssertEqual(Usage.streak(sample(), today: today, calendar: calendar), 2) }
}
final class TimeBackTests: XCTestCase {
    func testIdeasPreferAFewOfSomething() {
        // 65 minutes: 3 power naps fit; 16 coffees and 1 yoga class rank lower than nearer-to-3 counts.
        let ideas = TimeBack.ideas(for: 65 * 60)
        XCTAssertEqual(ideas.count, 3)
        XCTAssertTrue(ideas.contains { $0.activity.many == "power naps" && $0.count == 3 })
        XCTAssertEqual(ideas.map(\.activity.minutes), ideas.map(\.activity.minutes).sorted())
    }
    func testNoIdeasUnderACoffee() { XCTAssertTrue(TimeBack.ideas(for: 90).isEmpty) }
    func testNextGoal() {
        let goal = TimeBack.nextGoal(after: 15 * 60)
        XCTAssertEqual(goal.activity.many, "power naps")
        XCTAssertEqual(goal.secondsToGo, 300, accuracy: 0.5)
        XCTAssertEqual(goal.progress, 0.75, accuracy: 0.001)
        XCTAssertEqual(TimeBack.nextGoal(after: 100 * 3600).count, 2)
    }
    func testShelf() {
        let shelf = TimeBack.shelf(words: 30_000)
        XCTAssertEqual(shelf.passed?.title, "The Old Man and the Sea")
        XCTAssertEqual(shelf.next?.title, "The Great Gatsby")
        XCTAssertNil(TimeBack.shelf(words: 100).passed)
        XCTAssertEqual(TimeBack.shelf(words: 600).times, 2)
        XCTAssertNil(TimeBack.shelf(words: 600_000).next)
    }
    func testYearNeedsAWeek() {
        XCTAssertNil(TimeBack.perYear(secondsSaved: 600, daysTracked: 3))
        XCTAssertEqual(TimeBack.perYear(secondsSaved: 700, daysTracked: 7) ?? 0, 36_500, accuracy: 0.5)
    }
}
