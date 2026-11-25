import XCTest
@testable import WispCore

final class NoteLibraryTests: XCTestCase {
    private let notes = [
        SavedNote(id: "a", title: "Pricing review", startedAt: Date(timeIntervalSince1970: 100), duration: 60, source: "Zoom",
                  document: "Summary\n- Raise the Pro plan to $12\n\nTranscript\nYou: hi", audio: [], savedAt: Date()),
        SavedNote(id: "b", title: "Launch sync", startedAt: Date(timeIntervalSince1970: 200), duration: 60, source: "Google Meet",
                  document: "Summary\n- Launch moves to Friday", audio: [], savedAt: Date()),
    ]
    func testSource() {
        XCTAssertEqual(NoteLibrary.source(call: "Google Meet", imported: false), "Google Meet")
        XCTAssertEqual(NoteLibrary.source(call: nil, imported: false), "Desktop")
        XCTAssertEqual(NoteLibrary.source(call: "Zoom", imported: true), "Imported recording")
    }
    func testSortAndSearch() {
        XCTAssertEqual(NoteLibrary.sorted(notes).map(\.id), ["b", "a"])
        XCTAssertEqual(NoteLibrary.search(notes, "pro PLAN").map(\.id), ["a"])
        XCTAssertEqual(NoteLibrary.search(notes, "meet").map(\.id), ["b"])
        XCTAssertEqual(NoteLibrary.search(notes, " ").count, 2)
    }
    func testPreviewAndBlocks() {
        XCTAssertEqual(NoteLibrary.preview(notes[0].document), "Raise the Pro plan to $12")
        XCTAssertEqual(NoteLibrary.blocks("Summary\n- Point\nYou: hi\nPlain"), [.heading("Summary"), .bullet("Point"), .turn(speaker: "You", text: "hi"), .paragraph("Plain")])
    }
}
