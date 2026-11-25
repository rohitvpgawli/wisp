import XCTest
@testable import WispCore

final class VoicesTests: XCTestCase {
    let lines = [MeetingNotes.Line(speaker: .them, start: 0, text: "Thanks for joining, let's start with the launch."),
                 MeetingNotes.Line(speaker: .me, start: 4, text: "Sounds good."),
                 MeetingNotes.Line(speaker: .them, start: 6, text: "The build is ready for QA tomorrow morning."),
                 MeetingNotes.Line(speaker: .them, start: 10, text: "Hmm."),
                 MeetingNotes.Line(speaker: .them, start: 11, text: "And marketing needs the copy by Friday.")]
    let turns = [Voices.Turn(voice: "S7", start: 0, end: 3.5), Voices.Turn(voice: "S2", start: 6, end: 9.5),
                 Voices.Turn(voice: "S9", start: 10, end: 10.6), Voices.Turn(voice: "S7", start: 11, end: 14)]

    func testVoicesNumberedByFirstSpeech() {
        let voiced = Voices.label(lines, side: .them, turns: turns)
        XCTAssertEqual(voiced.map(\.name), ["Speaker 1", "You", "Speaker 2", "Speaker 2", "Speaker 1"])
        XCTAssertEqual(MeetingNotes.merge(voiced).count, 4)
        XCTAssertEqual(MeetingNotes.transcript(MeetingNotes.merge(voiced))[0], "Speaker 1: Thanks for joining, let's start with the launch.")
    }

    func testOneVoiceKeepsTheSideName() {
        XCTAssertEqual(Voices.label(lines, side: .them, turns: [Voices.Turn(voice: "A", start: 0, end: 20)]), lines)
        XCTAssertEqual(Voices.label(lines, side: .them, turns: []), lines)
    }

    func testSpeakerNames() {
        XCTAssertTrue(MeetingNotes.isSpeakerName("Speaker 2"))
        XCTAssertTrue(MeetingNotes.isSpeakerName("Others"))
        XCTAssertFalse(MeetingNotes.isSpeakerName("Note"))
        XCTAssertTrue(MeetingNotes.html(title: "T", subtitle: "s", document: "Speaker 2: Hello").contains("<b>Speaker 2</b>"))
    }
}
