import XCTest
@testable import WispCore
final class MeetingImportTests: XCTestCase {
    func testAccepts() {
        XCTAssertEqual(["Team sync.M4A", "call.mp4", "memo.mp3", "a.wav", "notes.txt", "noext"].map(MeetingImport.accepts), [true, true, true, true, false, false])
    }
    func testAttachment() {
        XCTAssertEqual(MeetingImport.attachment(size: 12_000_000), .original)
        XCTAssertEqual(MeetingImport.attachment(size: 50_000_001), .compactCopy)
    }
    func testPercent() {
        XCTAssertEqual(MeetingImport.percent(read: 600, transcribed: 0, duration: 600), 10)
        XCTAssertEqual(MeetingImport.percent(read: 600, transcribed: 300, duration: 600), 55)
        XCTAssertEqual(MeetingImport.percent(read: 700, transcribed: 700, duration: 600), 99)
        XCTAssertEqual(MeetingImport.percent(read: 5, transcribed: 5, duration: 0), 0)
    }
    func testTopicAndNotice() {
        XCTAssertEqual(MeetingImport.topic(fileName: "Team sync 3.m4a"), "Team sync 3")
        XCTAssertEqual(MeetingImport.topic(fileName: ".m4a"), "Recording")
        XCTAssertEqual(MeetingImport.notice(fileName: "a.m4a"), "Made from “a.m4a”. One recording can’t tell voices apart, so the transcript isn’t split by speaker.")
    }
    func testOneUnlabeledVoice() {
        XCTAssertEqual(MeetingNotes.transcript(MeetingNotes.merge([.init(speaker: .me, start: 0, text: "Hi."), .init(speaker: .me, start: 3, text: "Hello.")])), ["Hi. Hello."])
    }
}
