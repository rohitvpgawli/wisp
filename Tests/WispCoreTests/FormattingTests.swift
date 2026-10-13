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
    func testOrdinalsUnderTenAsWords() {
        XCTAssertEqual(Formatting.clean("The call is on the 5th floor, 2nd door."), "The call is on the fifth floor, second door.")
        XCTAssertEqual(Formatting.clean("1st, open the file."), "First, open the file.")
        XCTAssertEqual(Formatting.clean("Ship it on Oct 5th or the 3rd of May."), "Ship it on Oct 5th or the 3rd of May.")
        XCTAssertEqual(Formatting.clean("The 21st and 10th tries."), "The 21st and 10th tries.")
    }
    func testExplicitWeekdayCorrection() {
        XCTAssertEqual(Formatting.clean("Meet Friday scratch that Thursday."), "Meet Thursday.")
    }
}
