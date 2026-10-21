import XCTest
@testable import WispCore
final class ScreenTermsTests: XCTestCase {
    func testPartsSplitNamesAndDropExtensions() {
        XCTAssertEqual(ScreenTerms.parts(of: "NotesWidget.swift"), ["notes", "widget"])
        XCTAssertEqual(ScreenTerms.parts(of: "cursor_formatting.ts"), ["cursor", "formatting"])
        XCTAssertEqual(ScreenTerms.parts(of: "useState"), ["use", "state"])
        XCTAssertEqual(ScreenTerms.parts(of: "HTTPServer"), ["http", "server"])
        XCTAssertEqual(ScreenTerms.parts(of: "test-core.sh"), ["test", "core"])
        XCTAssertEqual(ScreenTerms.parts(of: "Model"), ["model"])
        XCTAssertEqual(ScreenTerms.parts(of: "Base64Encoder"), ["base64", "encoder"])
        XCTAssertEqual(ScreenTerms.parts(of: "gpt4o"), ["gpt4o"])
        XCTAssertEqual(ScreenTerms.parts(of: "notes.backup"), ["notes", "backup"])
    }
    func testFileExtensionIsKnownOnly() {
        XCTAssertEqual(ScreenTerms.fileExtension("NotesWidget.swift"), "swift")
        XCTAssertEqual(ScreenTerms.fileExtension("Model"), nil)
        XCTAssertEqual(ScreenTerms.fileExtension("notes.backup"), nil)
    }
    func testExtractKeepsIdentifiersAndFiles() {
        let names = ScreenTerms.extract(["NotesWidget.swift", "let model = Model()", "func cursorFormatting() {", "well-known issue", "Sources/Wisp/Model.swift", "the quick brown fox"])
        XCTAssertTrue(names.contains("NotesWidget.swift"))
        XCTAssertTrue(names.contains("cursorFormatting"))
        XCTAssertTrue(names.contains("Model.swift"))
        XCTAssertFalse(names.contains("well-known"))
        XCTAssertFalse(names.contains("quick"))
        XCTAssertFalse(names.contains("Model"))
        XCTAssertFalse(names.contains("model"))
    }
    func testExtractOrdersByFrequencyAndRespectsLimit() {
        let names = ScreenTerms.extract(["useState useState", "useState", "cursorFormatting"], limit: 1)
        XCTAssertEqual(names, ["useState"])
    }
    func testApplyJoinsSpokenFileName() {
        XCTAssertEqual(ScreenTerms.apply("open notes widget dot swift", terms: ["NotesWidget.swift", "cursorFormatting", "useState", "Model.swift"]), "open NotesWidget.swift")
        XCTAssertEqual(ScreenTerms.apply("edit model dot swift", terms: ["NotesWidget.swift", "cursorFormatting", "useState", "Model.swift"]), "edit Model.swift")
    }
    func testApplyJoinsSpokenNameWithoutExtension() {
        XCTAssertEqual(ScreenTerms.apply("open notes widget", terms: ["NotesWidget.swift", "cursorFormatting", "useState", "Model.swift"]), "open NotesWidget")
        XCTAssertEqual(ScreenTerms.apply("call use state here", terms: ["NotesWidget.swift", "cursorFormatting", "useState", "Model.swift"]), "call useState here")
        XCTAssertEqual(ScreenTerms.apply("Notes widget is broken", terms: ["NotesWidget.swift"]), "NotesWidget is broken")
    }
    func testApplyKeepsSentencePeriod() {
        XCTAssertEqual(ScreenTerms.apply("rename cursor formatting.", terms: ["NotesWidget.swift", "cursorFormatting", "useState", "Model.swift"]), "rename cursorFormatting.")
    }
    func testApplyNeverTurnsOneWordIntoFileName() {
        XCTAssertEqual(ScreenTerms.apply("the model is fine", terms: ["NotesWidget.swift", "cursorFormatting", "useState", "Model.swift"]), "the model is fine")
    }
    func testApplyWithNoTermsChangesNothing() {
        XCTAssertEqual(ScreenTerms.apply("open notes widget dot swift", terms: []), "open notes widget dot swift")
    }
}
