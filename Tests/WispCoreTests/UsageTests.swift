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
