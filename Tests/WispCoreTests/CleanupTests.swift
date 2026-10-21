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
    func testScratchKeepsAbbreviations() {
        XCTAssertEqual(VoiceCommands.applyScratch("Let's meet at 3:30 p.m. on Thursday, about Node.js 3.5 e.g. pricing."), "Let's meet at 3:30 p.m. on Thursday, about Node.js 3.5 e.g. pricing.")
        XCTAssertEqual(VoiceCommands.applyScratch("Meet at 3:30 p.m., scratch that. Meet at 4 p.m. on Friday."), "Meet at 4 p.m. on Friday.")
        XCTAssertEqual(TextProcessor.process(VoiceCommands.applyScratch(Segmenting.tidy("Call me at 3:30 p.m.")), commands: true, cleanup: true, dictionary: [], snippets: []), "Call me at 3:30 p.m.")
        XCTAssertEqual(Segmenting.tidy(" Beta goes out Friday at 3:30 p.m., and e.g., ads. Is it 3 p.m.?"), "Beta goes out Friday at 3:30 p.m., and e.g., ads. Is it 3 p.m.?")
        XCTAssertEqual(Segmenting.tidy("Okay.,"), "Okay.")
    }
}
