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
    func testMeetingLinesFromWords() {
        let words: [EngineChoice.Word] = [("Uh", 0.0, 0.2, 0.9), ("Hi", 0.3, 0.5, 0.95), ("team.", 0.5, 0.8, 0.95), ("Ship", 1.0, 1.2, 0.9),
            ("it", 1.2, 1.3, 0.9), ("Friday", 1.3, 1.6, 0.9), ("Then", 4.0, 4.2, 0.9), ("we", 4.2, 4.3, 0.9), ("talk.", 4.3, 4.6, 0.9), ("Yeah.", 9.0, 9.2, 0.5)]
            .map { EngineChoice.Word(text: $0.0, start: $0.1, end: $0.2, confidence: $0.3) }
        XCTAssertEqual(EngineChoice.lines(words, speaker: .them).map { "\($0.start)|\($0.text)" }.joined(separator: " / "), "0.0|Hi team. / 1.0|Ship it Friday / 4.0|Then we talk.")
    }
    func testMeetingSideChoice() {
        let apple = [MeetingNotes.Line(speaker: .me, start: 0, text: "We fixed the onboarding bog and the next build is green today.")]
        XCTAssertEqual(EngineChoice.side(apple: apple, accurate: [.init(speaker: .me, start: 0, text: "We fixed the onboarding bug and the next build is green today.")]).source, .accurate)
        XCTAssertEqual(EngineChoice.side(apple: apple, accurate: [.init(speaker: .me, start: 0, text: "We fixed it.")]).source, .apple)
        XCTAssertEqual(EngineChoice.side(apple: apple, accurate: []).source, .apple)
    }
    func testMicrophoneEchoIsDropped() {
        let lines: [MeetingNotes.Line] = [.init(speaker: .me, start: 8.2, text: "Elon Musk has called 2008 the worst year of his life."),
            .init(speaker: .them, start: 44.4, text: "My 1st guess is the man who made electric cars a thing, and is working on reusable rockets."),
            .init(speaker: .me, start: 44.5, text: "My first guess is the man who made electric cars a thing and is working on reusable rocket."),
            .init(speaker: .me, start: 50, text: "Yes, exactly."), .init(speaker: .me, start: 52, text: "I think it's Elon Musk, honestly.")]
        XCTAssertEqual(MeetingNotes.withoutEcho(lines).map { "\($0.speaker.rawValue) \(Int($0.start))" }.joined(separator: ", "), "You 8, Others 44, You 50, You 52")
        XCTAssertEqual(MeetingNotes.withoutEcho(lines.filter { $0.speaker == .me }).count, 4)
    }
    func testShortEchoAndLiveEcho() {
        let lines: [MeetingNotes.Line] = [.init(speaker: .them, start: 24.0, text: "No."), .init(speaker: .me, start: 24.2, text: "No."),
            .init(speaker: .them, start: 30.0, text: "Do you work weekends?"), .init(speaker: .me, start: 33.0, text: "No.")]
        XCTAssertEqual(MeetingNotes.withoutEcho(lines).map { "\($0.speaker.rawValue) \(Int($0.start))" }.joined(separator: ", "), "Others 24, Others 30, You 33")
        XCTAssertTrue(MeetingNotes.echoes("well I'm so thrilled you're", of: ["Well, I'm so thrilled you're here", ""]))
        XCTAssertFalse(MeetingNotes.echoes("I think we should ship it", of: ["Well, I'm so thrilled you're here"]))
    }
    func testWordTimedEcho() {
        let video = [("You", 40.3, 40.5), ("really", 40.5, 40.7), ("do.", 40.8, 41.0), ("Yeah,", 41.9, 42.0), ("you", 42.1, 42.2), ("like", 42.3, 42.5), ("laughing.", 42.5, 42.9),
                     ("Do", 50.0, 50.2), ("you", 50.2, 50.3), ("agree?", 50.3, 50.7)]
            .map { EngineChoice.Word(text: $0.0, start: $0.1, end: $0.2, confidence: 0.9) }
        let mic = [("You", 41.0, 41.2), ("like", 41.3, 41.5), ("I", 41.6, 41.7), ("do.", 41.8, 42.0), ("I", 52.0, 52.1), ("do.", 52.2, 52.4)]
            .map { EngineChoice.Word(text: $0.0, start: $0.1, end: $0.2, confidence: 0.9) }
        XCTAssertEqual(EngineChoice.lines(mic, speaker: .me, echoOf: video).map(\.text).joined(separator: " | "), "I do.")
    }
    func testCallAppsAndCalendarEvent() {
        XCTAssertEqual(CallApps.name(forBundleID: "us.zoom.xos"), "Zoom")
        XCTAssertEqual(CallApps.name(forBundleID: "com.google.Chrome.helper"), "Chrome")
        XCTAssertEqual(CallApps.name(forBundleID: "studio.wisp.mac"), nil)
        XCTAssertEqual(CallApps.question(app: "Chrome"), "A call in Chrome?")
        let nine = Date(timeIntervalSince1970: 1_800_000_000)
        let events = [MeetingEvent.Event(title: "Focus time", start: nine - 3600, end: nine + 3600),
                      MeetingEvent.Event(title: "Launch sync", start: nine + 300, end: nine + 2100, attendees: ["Priya", "Alex"])]
        XCTAssertEqual(MeetingEvent.pick(events, at: nine)?.title, "Launch sync")
        XCTAssertEqual(MeetingEvent.context(events[1]), "Calendar event: Launch sync. Invited: Priya, Alex.")
    }
    func testUnsureDisagreeingReadingKeepsApple() {
        XCTAssertEqual(EngineChoice.pick(apple: "Yeah, she's so cool, no?", accurate: "Yeah the copy ignore at least so cool no other separate", confidence: 0.76).text, "Yeah, she's so cool, no?")
        XCTAssertEqual(EngineChoice.pick(apple: "Ship it today.", accurate: "Ship it today and then we will see what the team says.", confidence: 0.8).text, "Ship it today.")
    }
    func testSureOrAgreeingReadingWins() {
        XCTAssertEqual(EngineChoice.pick(apple: "Mike check.", accurate: "Mic check.", confidence: 0.9).text, "Mic check.")
        XCTAssertEqual(EngineChoice.pick(apple: "Look back window plus unique key.", accurate: "Look back window plus unique key.", confidence: 0.8).source, .accurate)
    }
}
