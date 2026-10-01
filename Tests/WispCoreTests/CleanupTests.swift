import XCTest
@testable import WispCore
final class CleanupTests: XCTestCase {
    func testRejectsDroppingOnlyTheCue() {
        XCTAssertFalse(CleanupCheck.accept(original: "set up a meeting for this coming Thursday? No, Friday, make it Friday.", cleaned: "Set up a meeting for this coming Thursday? Friday, make it Friday."))
        XCTAssertFalse(CleanupCheck.accept(original: "a meeting for this Friday? No scratch that. Make it Saturday.", cleaned: "A meeting for this Friday? Make it Saturday."))
    }
    func testAcceptsRealResolution() {
        XCTAssertTrue(CleanupCheck.accept(original: "a meeting for this Friday no scratch that make it Saturday", cleaned: "A meeting for this Saturday."))
    }
    func testRejectsAnswersAndDroppedMeaning() {
        XCTAssertFalse(CleanupCheck.accept(original: "what is the capital of France", cleaned: "The capital of France is Paris."))
        XCTAssertFalse(CleanupCheck.accept(original: "we could uh maybe ship the update on Friday", cleaned: "We could ship the update on Friday."))
    }
    func testCapitalAfterMidTextFiller() {
        XCTAssertEqual(Formatting.clean("Should save us a lot. Um, not a lot, but good enough."), "Should save us a lot. Not a lot, but good enough.")
        XCTAssertEqual(Formatting.clean("um, do not send it"), "do not send it")
    }
}
