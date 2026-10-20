import XCTest
@testable import WispCore
final class EngineChoiceTests: XCTestCase {
    func testAccurateWordsWinAndKeepApplesLeadingSpace() {
        XCTAssertEqual(EngineChoice.pick(apple: " We fixed the onboarding bog.", accurate: "We fixed the onboarding bug.", confidence: 0.95).text, " We fixed the onboarding bug.")
    }
    func testFallsBackToApple() {
        XCTAssertEqual(EngineChoice.pick(apple: "Hello there.", accurate: nil, confidence: 0).text, "Hello there.")
        XCTAssertEqual(EngineChoice.pick(apple: "", accurate: "Yeah.", confidence: 0.63).text, "")
        XCTAssertEqual(EngineChoice.pick(apple: "Hi Alex, the beta goes out next Tuesday and the page is ready.", accurate: "Hi Alex.", confidence: 0.97).text,
                       "Hi Alex, the beta goes out next Tuesday and the page is ready.")
    }
    func testDropsFillers() {
        XCTAssertEqual(EngineChoice.withoutFillers("Uh, so I think um the flow needs uh work."), "So I think the flow needs work.")
        XCTAssertEqual(EngineChoice.withoutFillers("Mm-hmm. Hold on, uh-huh."), "Mm-hmm. Hold on, uh-huh.")
        XCTAssertEqual(EngineChoice.withoutFillers("Yeah, sounds good. Uh grab coffee on the way."), "Yeah, sounds good. Grab coffee on the way.")
    }
    func testLanguages() {
        XCTAssertTrue(EngineChoice.supports(locale: "en-IN"))
        XCTAssertTrue(EngineChoice.supports(locale: "de_DE"))
        XCTAssertFalse(EngineChoice.supports(locale: "hi-IN"))
        XCTAssertFalse(EngineChoice.supports(locale: "mul-IN"))
    }
    func testTimesAndHundreds() {
        XCTAssertEqual(Formatting.clean("Invites go out Friday at 3 30 pm, and 3.30pm too."), "Invites go out Friday at 3:30 PM, and 3:30 PM too.")
        XCTAssertEqual(Formatting.clean("The call starts at 10.30 AM."), "The call starts at 10:30 AM.")
        XCTAssertEqual(Formatting.clean("Call me at 3:30 p.m."), "Call me at 3:30 p.m.")
        XCTAssertEqual(Formatting.clean("Starts at 1030 a.m. sharp, ends 1130 AM."), "Starts at 10:30 a.m. sharp, ends 11:30 AM.")
        XCTAssertEqual(Formatting.clean("The budget went up to twelve hundred dollars."), "The budget went up to $1,200.")
    }
    func testRecognizersSpellingsOfTools() {
        XCTAssertEqual(TechVocabulary.apply("Moving to Versale, then Warcell and Worcel. Build a voice in 11 labs or Eleven Labs, render in seed dance."),
                       "Moving to Vercel, then Vercel and Vercel. Build a voice in ElevenLabs or ElevenLabs, render in Seedance.")
    }
}
