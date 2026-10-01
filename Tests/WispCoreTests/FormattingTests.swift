import XCTest
@testable import WispCore
final class FormattingTests: XCTestCase {
    func testSupportedTimeAndMoney() {
        XCTAssertEqual(Formatting.clean("Meet at ten thirty AM."), "Meet at 10:30 AM.")
        XCTAssertEqual(Formatting.clean("Budget three hundred dollars"), "Budget $300")
    }
    func testAmbiguityPreserved() {
        XCTAssertEqual(Formatting.clean("one two dollars"), "one two dollars")
        XCTAssertEqual(Formatting.clean("At 9960 AM"), "At 9960 AM")
        XCTAssertEqual(Formatting.clean("I like this, you know."), "I like this, you know.")
    }
    func testExplicitWeekdayCorrection() {
        XCTAssertEqual(Formatting.clean("Meet Friday scratch that Thursday."), "Meet Thursday.")
    }
}
