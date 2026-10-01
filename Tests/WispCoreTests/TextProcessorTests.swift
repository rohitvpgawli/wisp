import XCTest
@testable import WispCore
final class TextProcessorTests: XCTestCase {
    func process(_ text: String, commands: Bool = true, dictionary: [Replacement] = [], snippets: [Replacement] = []) -> String {
        TextProcessor.process(text, commands: commands, dictionary: dictionary, snippets: snippets)
    }
    func testLiteralCommandsRemainWords() { XCTAssertEqual(process("say literally comma now"), "say comma now") }
    func testPunctuationAndLineBreaks() { XCTAssertEqual(process("Hello comma world new paragraph Next"), "Hello, world\n\nNext") }
    func testDictionaryDoesNotReplaceInsideWords() { XCTAssertEqual(process("cat concatenate Cat", dictionary: [.init(spoken: "cat", written: "Kit")]), "Kit concatenate Kit") }
    func testReplacementPreservesDollarAndBackslash() { XCTAssertEqual(process("price", dictionary: [.init(spoken: "price", written: "$20\\day")]), "$20\\day") }
    func testSnippetMustMatchWholeUtterance() {
        let snippets = [Replacement(spoken: "my sign off", written: "Thanks,\nRohit")]
        XCTAssertEqual(process("My sign off.", snippets: snippets), "Thanks,\nRohit")
        XCTAssertEqual(process("Please change my sign off", snippets: snippets), "Please change my sign off")
    }
    func testSnippetIsNeverRewritten() { XCTAssertEqual(process("signature", snippets: [.init(spoken: "signature", written: "comma new line")]), "comma new line") }
    func testCommandsAreOptIn() { XCTAssertEqual(process("comma new line", commands: false), "comma new line") }
    func testSilenceDoesNotInsertAnything() { XCTAssertEqual(process(" \n  "), "") }
    func testMeaningAndNumbersUnchanged() { XCTAssertEqual(process("Do not ship 1030 units to Jane."), "Do not ship 1030 units to Jane.") }
}
