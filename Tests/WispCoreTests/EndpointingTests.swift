import XCTest
@testable import WispCore
final class EndpointingTests: XCTestCase {
    func decide(_ silence: TimeInterval, text: Bool = true, readyAgo: TimeInterval? = 10, held: Bool = false, pause: TimeInterval = 2) -> Endpointing.Decision {
        let now = Date()
        return Endpointing.decide(now: now, lastEvidence: now.addingTimeInterval(-silence), hasText: text, recognizerReadyAt: readyAgo.map { now.addingTimeInterval(-$0) }, held: held, pause: pause)
    }
    func progress(_ decision: Endpointing.Decision) -> Double { if case .listen(let p) = decision { return p }; return -1 }
    func testSpeakingKeepsListening() { XCTAssertEqual(decide(0.1), .listen(pauseProgress: 0)) }
    func testPauseFinishes() { XCTAssertEqual(decide(2.0), .finish) }
    func testPauseJustShortKeepsListening() { XCTAssertEqual(progress(decide(1.9)), 0.9375, accuracy: 0.001) }
    func testHoldingNeverAutoStops() { XCTAssertEqual(decide(30, held: true), .listen(pauseProgress: 0)) }
    func testNothingSaidDismisses() { XCTAssertEqual(decide(9, text: false), .dismiss) }
    func testLoadingModelNeverDismisses() { XCTAssertEqual(decide(30, text: false, readyAgo: nil), .listen(pauseProgress: 0)) }
    func testRecentlyReadyDoesNotDismiss() { XCTAssertEqual(decide(30, text: false, readyAgo: 3), .listen(pauseProgress: 0)) }
    func testNoiseGateIgnoresSteadyNoise() {
        var gate = NoiseGate()
        for _ in 0..<40 { _ = gate.isSpeech(0.3) }
        XCTAssertFalse(gate.isSpeech(0.32))
        XCTAssertTrue(gate.isSpeech(0.75))
    }
}
final class JoiningTests: XCTestCase {
    func testSentencesJoinWithSpace() { XCTAssertEqual(Joining.separator(after: "Hello there.", before: "How are you?", sameField: true), " ") }
    func testDifferentFieldHasNoSpace() { XCTAssertEqual(Joining.separator(after: "Hello there.", before: "How are you?", sameField: false), "") }
    func testNoSpaceAfterNewline() { XCTAssertEqual(Joining.separator(after: "Dear Sam,\n", before: "Thanks", sameField: true), "") }
    func testNoSpaceBeforePunctuation() { XCTAssertEqual(Joining.separator(after: "Hello", before: ", world", sameField: true), "") }
    func testNewSessionSpacedFromWordOrNumber() {
        XCTAssertEqual(Joining.lead(before: "e", next: "How's it going"), " ")
        XCTAssertEqual(Joining.lead(before: "0", next: "Cool"), " ")
        XCTAssertEqual(Joining.lead(before: "(", next: "Mike"), "")
        XCTAssertEqual(Joining.lead(before: "“", next: "Mike"), "")
    }
    func testNewSessionSpacedFromSentenceInField() { XCTAssertEqual(Joining.lead(before: ".", next: "Mike, check the deck."), " ") }
    func testNewSessionLeadOnlyAfterPunctuation() {
        XCTAssertEqual(Joining.lead(before: nil, next: "Mike"), "")
        XCTAssertEqual(Joining.lead(before: " ", next: "Mike"), "")
        XCTAssertEqual(Joining.lead(before: "\n", next: "Mike"), "")
        XCTAssertEqual(Joining.lead(before: ".", next: ", then"), "")
    }
}
