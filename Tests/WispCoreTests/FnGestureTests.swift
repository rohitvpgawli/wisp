import XCTest
@testable import WispCore
final class FnGestureTests: XCTestCase {
    let fnDown = FnGesture.Event.fn(down: true, otherModifiers: false)
    let fnUp = FnGesture.Event.fn(down: false, otherModifiers: false)
    let oDown = FnGesture.Event.keyDown(code: 31, fnDown: true, otherModifiers: false, autorepeat: false)
    let oUp = FnGesture.Event.keyUp(code: 31)
    func run(_ events: [FnGesture.Event]) -> String {
        var g = FnGesture()
        return events.map { event -> String in
            let r = g.handle(event)
            return "\(r.action)\(r.consume ? "+eat" : "")\(r.scheduleHold.map { "+hold\($0)" } ?? "")"
        }.joined(separator: " ")
    }
    func testHoldTalksReleaseInserts() { XCTAssertEqual(run([fnDown, .holdElapsed(press: 1), fnUp]), "none+hold1 startPushToTalk releasePushToTalk") }
    func testShortTapDoesNothing() { XCTAssertEqual(run([fnDown, fnUp, .holdElapsed(press: 1)]), "none+hold1 none none") }
    func testFnOTogglesContinuousAndEatsO() { XCTAssertEqual(run([fnDown, oDown, .holdElapsed(press: 1), oUp, fnUp]), "none+hold1 toggleContinuous+eat none none+eat none") }
    func testAutorepeatEatenWithoutToggling() { XCTAssertEqual(run([fnDown, oDown, .keyDown(code: 31, fnDown: true, otherModifiers: false, autorepeat: true), oUp]), "none+hold1 toggleContinuous+eat none+eat none+eat") }
    func testOReleasedAfterFnStillEaten() { XCTAssertEqual(run([fnDown, oDown, fnUp, oUp]), "none+hold1 toggleContinuous+eat none none+eat") }
    func testSlowFnOSwitchesToContinuous() { XCTAssertEqual(run([fnDown, .holdElapsed(press: 1), oDown, oUp, fnUp]), "none+hold1 startPushToTalk toggleContinuous+eat none+eat none") }
    func testPlainOUntouched() { XCTAssertEqual(run([.keyDown(code: 31, fnDown: false, otherModifiers: false, autorepeat: false), oUp]), "none none") }
    func testFnDeleteNeverOpensMicrophone() { XCTAssertEqual(run([fnDown, .keyDown(code: 51, fnDown: true, otherModifiers: false, autorepeat: false), .holdElapsed(press: 1), fnUp]), "none+hold1 none none none") }
    func testKeyWhileTalkingReported() { XCTAssertEqual(run([fnDown, .holdElapsed(press: 1), .keyDown(code: 123, fnDown: true, otherModifiers: false, autorepeat: false), fnUp]), "none+hold1 startPushToTalk keyWhileTalking releasePushToTalk") }
    func testShiftMakesChord() { XCTAssertEqual(run([fnDown, .modifiers(fnDown: true, otherModifiers: true), .holdElapsed(press: 1), fnUp]), "none+hold1 none none none") }
    func testCommandHeldMakesChord() { XCTAssertEqual(run([.fn(down: true, otherModifiers: true), fnUp]), "none none") }
    func testGlobeKeyDownDoesNotCancel() { XCTAssertEqual(run([fnDown, .keyDown(code: 179, fnDown: true, otherModifiers: false, autorepeat: false), .holdElapsed(press: 1), fnUp]), "none+hold1 none startPushToTalk releasePushToTalk") }
    func testMissedReleaseEndsOldHold() { XCTAssertEqual(run([fnDown, .holdElapsed(press: 1), fnDown, .holdElapsed(press: 1), .holdElapsed(press: 2), fnUp]), "none+hold1 startPushToTalk releasePushToTalk+hold2 none startPushToTalk releasePushToTalk") }
    func testMissedReleaseSeenInFlags() { XCTAssertEqual(run([fnDown, .holdElapsed(press: 1), .modifiers(fnDown: false, otherModifiers: true)]), "none+hold1 startPushToTalk releasePushToTalk") }
    func testResetReleases() { XCTAssertEqual(run([fnDown, .holdElapsed(press: 1), .reset, fnUp]), "none+hold1 startPushToTalk releasePushToTalk none") }
    func testControlOIsNotContinuous() { XCTAssertEqual(run([fnDown, .keyDown(code: 31, fnDown: true, otherModifiers: true, autorepeat: false)]), "none+hold1 none") }
    let nDown = FnGesture.Event.keyDown(code: 45, fnDown: true, otherModifiers: false, autorepeat: false)
    let nUp = FnGesture.Event.keyUp(code: 45)
    func testFnNTogglesNotesAndEatsN() { XCTAssertEqual(run([fnDown, nDown, .holdElapsed(press: 1), nUp, fnUp]), "none+hold1 toggleNotes+eat none none+eat none") }
    func testFnNWhileTalkingTogglesNotes() { XCTAssertEqual(run([fnDown, .holdElapsed(press: 1), nDown, nUp, fnUp]), "none+hold1 startPushToTalk toggleNotes+eat none+eat none") }
    func testPlainNUntouched() { XCTAssertEqual(run([.keyDown(code: 45, fnDown: false, otherModifiers: false, autorepeat: false), nUp]), "none none") }
    let rDown = FnGesture.Event.keyDown(code: 15, fnDown: true, otherModifiers: false, autorepeat: false)
    let rUp = FnGesture.Event.keyUp(code: 15)
    func testFnVPastesLast() { XCTAssertEqual(run([fnDown, .keyDown(code: 9, fnDown: true, otherModifiers: false, autorepeat: false), .keyUp(code: 9), fnUp]), "none+hold1 pasteLast+eat none+eat none") }
    func testFnRDrivesCommandMode() { XCTAssertEqual(run([fnDown, rDown, .keyDown(code: 15, fnDown: true, otherModifiers: false, autorepeat: true), fnUp, rUp]), "none+hold1 commandPress+eat none+eat none commandRelease+eat") }
    func testResetReleasesCommandMode() { XCTAssertEqual(run([fnDown, rDown, .reset]), "none+hold1 commandPress+eat commandRelease") }
}
