import XCTest
@testable import WispCore
final class CommandModeTests: XCTestCase {
    func testPromptNamesInstructionAndText() {
        XCTAssertEqual(CommandMode.prompt(selection: "hey team update", instruction: "  make this friendlier \n"),
                       "Instruction: make this friendlier\nText:\nhey team update")
    }
    func testPromptKeepsSelectionLinesAsTheyWere() {
        XCTAssertEqual(CommandMode.prompt(selection: "one\ntwo", instruction: "bullets"), "Instruction: bullets\nText:\none\ntwo")
    }
    func testDropsPreambleLine() {
        XCTAssertEqual(CommandMode.accept(reply: "Here's the rewrite:\nHi team, quick update.", selection: "hey team update"), "Hi team, quick update.")
        XCTAssertEqual(CommandMode.accept(reply: "Sure, here it is:\nHi team.", selection: "hey team"), "Hi team.")
    }
    func testStripsWrappingQuotes() {
        XCTAssertEqual(CommandMode.accept(reply: "\"Thanks so much!\"", selection: "thanks"), "Thanks so much!")
        XCTAssertEqual(CommandMode.accept(reply: "“Thanks so much!”", selection: "thanks"), "Thanks so much!")
    }
    func testKeepsQuotesWhenSelectionStartsWithOne() {
        XCTAssertEqual(CommandMode.accept(reply: "\"Thanks so much!\"", selection: "\"thanks\""), "\"Thanks so much!\"")
    }
    func testStripsCodeFence() {
        XCTAssertEqual(CommandMode.accept(reply: "```\n- one\n- two\n```", selection: "one, two"), "- one\n- two")
        XCTAssertEqual(CommandMode.accept(reply: "```markdown\n- one\n- two\n```", selection: "one, two"), "- one\n- two")
    }
    func testRejectsEmptyReply() {
        XCTAssertNil(CommandMode.accept(reply: "", selection: "x"))
        XCTAssertNil(CommandMode.accept(reply: "  \n ", selection: "x"))
        XCTAssertNil(CommandMode.accept(reply: "Here's the rewrite:", selection: "x"))
    }
    func testRejectsOverlongReply() {
        XCTAssertNil(CommandMode.accept(reply: String(repeating: "a", count: 5000), selection: "short"))
    }
    func testAllowsLongerReplyForLongerSelection() {
        let selection = String(repeating: "word ", count: 200)
        let reply = String(repeating: "b", count: 900)
        XCTAssertEqual(CommandMode.accept(reply: reply, selection: selection), reply)
    }
    func testRejectsUnchangedSelection() {
        XCTAssertNil(CommandMode.accept(reply: "same", selection: "same"))
        XCTAssertNil(CommandMode.accept(reply: "same\n", selection: " same "))
    }
    func testKeepsInternalNewlines() {
        XCTAssertEqual(CommandMode.accept(reply: "- one\n- two\n- three", selection: "one two three"), "- one\n- two\n- three")
    }
    func testInstructionNeedsAWord() {
        XCTAssertTrue(CommandMode.isInstruction("make this friendlier"))
        XCTAssertTrue(CommandMode.isInstruction("  translate to Spanish "))
        XCTAssertFalse(CommandMode.isInstruction(""))
        XCTAssertFalse(CommandMode.isInstruction(" ... 123 "))
    }
}
