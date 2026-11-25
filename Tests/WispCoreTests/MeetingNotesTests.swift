import XCTest
@testable import WispCore
final class MeetingNotesTests: XCTestCase {
    func testMergeOrdersAndLabels() {
        let lines: [MeetingNotes.Line] = [.init(speaker: .them, start: 5, text: "Can we ship Friday?"), .init(speaker: .me, start: 0, text: "Hi all."),
                                          .init(speaker: .me, start: 2, text: "Quick sync on the launch."), .init(speaker: .them, start: 7, text: " ")]
        XCTAssertEqual(MeetingNotes.transcript(MeetingNotes.merge(lines)), ["You: Hi all. Quick sync on the launch.", "Others: Can we ship Friday?"])
        XCTAssertEqual(MeetingNotes.transcript(MeetingNotes.merge([.init(speaker: .me, start: 0, text: "Note to self.")])), ["Note to self."])
    }
    func testLongSpeechSplits() {
        let speech = (1...30).map { "Sentence number \($0) is here." }.joined(separator: " ")
        XCTAssertEqual(MeetingNotes.merge([.init(speaker: .me, start: 0, text: speech)]).map { MeetingNotes.words($0.text) }, [90, 60])
    }
    func testChunks() {
        XCTAssertEqual(MeetingNotes.chunks(["one two three", "four five", "six"], words: 4), ["one two three", "four five\nsix"])
    }
    func testParse() {
        let notes = MeetingNotes.parse("""
        **Title:** Launch sync
        ## Summary
        - The launch moves to Friday.
        Nonetheless, QA needs two more days.
        Decisions:
        1. Ship Friday
        ACTION ITEMS
        • Priya books the room
        - [ ] Rohit updates the pricing page
        """)
        XCTAssertEqual(notes.title, "Launch sync")
        XCTAssertEqual(notes.summary, ["The launch moves to Friday.", "Nonetheless, QA needs two more days."])
        XCTAssertEqual(notes.decisions, ["Ship Friday"])
        XCTAssertEqual(notes.actions, ["Priya books the room", "Rohit updates the pricing page"])
        XCTAssertTrue(MeetingNotes.parse("Action items:\n- None.").actions.isEmpty)
        XCTAssertTrue(MeetingNotes.parse("Decisions:\nNo decisions were made.").decisions.isEmpty)
    }
    func testTitle() {
        let utc = TimeZone(identifier: "UTC")!
        XCTAssertEqual(MeetingNotes.title(topic: " Launch sync.", date: Date(timeIntervalSince1970: 1_791_906_060), timeZone: utc), "Launch sync")
        XCTAssertEqual(MeetingNotes.title(topic: "", date: Date(timeIntervalSince1970: 1_791_906_060), timeZone: utc), "Meeting on Oct 13")
        XCTAssertEqual(MeetingNotes.title(topic: "Wisp-2026-10-20 17:51- Pricing review", date: Date(), timeZone: utc), "Pricing review")
    }
    func testDocumentAndHTML() {
        let document = MeetingNotes.document(notes: .init(summary: ["Launch moves"], actions: ["You: tell marketing"]), transcript: ["You: hi", "Others: hello"])
        XCTAssertEqual(document, "Summary\n- Launch moves\n\nAction items\n- You: tell marketing\n\nTranscript\nYou: hi\n\nOthers: hello")
        XCTAssertEqual(MeetingNotes.html(title: "A <b>", subtitle: "Today", document: document + "\n\n## Extra\nx < y"),
                       "<div><h1>A &lt;b&gt;</h1></div><div>Today</div><div><br></div><div><h2>Summary</h2></div><ul><li>Launch moves</li></ul><div><br></div><div><h2>Action items</h2></div><ul><li>You: tell marketing</li></ul><div><br></div><div><h2>Transcript</h2></div><div><b>You</b>: hi</div><div><br></div><div><b>Others</b>: hello</div><div><br></div><div><br></div><div><h2>Extra</h2></div><div>x &lt; y</div>")
    }
}
