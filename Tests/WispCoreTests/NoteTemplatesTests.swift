import XCTest
@testable import WispCore
final class NoteTemplatesTests: XCTestCase {
    func testGuidance() {
        XCTAssertTrue(NoteTemplate.general.guidance == nil)
        for template in NoteTemplate.allCases where template != .general {
            XCTAssertTrue(template.guidance != nil)
        }
        XCTAssertEqual(NoteTemplate.oneOnOne.name, "1:1")
    }
    func testRecentKeepsWholeLines() {
        let transcript = ["one two three", "four five", "six seven eight nine"]
        XCTAssertEqual(CatchUp.recent(transcript, words: 6), ["four five", "six seven eight nine"])
        XCTAssertEqual(CatchUp.recent(transcript, words: 2), ["six seven eight nine"])
        XCTAssertEqual(CatchUp.recent(transcript, words: 100), transcript)
        XCTAssertTrue(CatchUp.recent([]).isEmpty)
    }
    func testParseBullets() {
        XCTAssertEqual(CatchUp.parse("- a\n- b\n• c\n* d\n- e"), ["a", "b", "c", "d"])
        XCTAssertEqual(CatchUp.parse("1. x\n2. y"), ["x", "y"])
        XCTAssertTrue(CatchUp.parse("None").isEmpty)
    }
    func testParsePlainLinesFallBack() {
        XCTAssertEqual(CatchUp.parse("Pricing is under review.\n\nQA needs two days."), ["Pricing is under review.", "QA needs two days."])
    }
}
