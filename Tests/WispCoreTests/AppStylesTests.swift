import XCTest
@testable import WispCore
final class AppStylesTests: XCTestCase {
    func testDefaultStylesByApp() {
        XCTAssertEqual(AppStyles.defaultStyle(forBundleID: "com.apple.Terminal"), .code)
        XCTAssertEqual(AppStyles.defaultStyle(forBundleID: "com.tinyspeck.slackmacgap"), .casual)
        XCTAssertEqual(AppStyles.defaultStyle(forBundleID: "com.apple.Safari"), .standard)
        XCTAssertEqual(AppStyles.defaultStyle(forBundleID: "com.todesktop.230313mzl4w4u92"), .standard)
    }
    func testCodeAppsIncludeEditors() {
        XCTAssertTrue(AppStyles.isCodeApp("com.apple.Terminal"))
        XCTAssertTrue(AppStyles.isCodeApp("com.todesktop.230313mzl4w4u92"))
        XCTAssertTrue(AppStyles.isCodeApp("com.microsoft.VSCodeInsiders"))
        XCTAssertTrue(AppStyles.isCodeApp("com.jetbrains.intellij"))
        XCTAssertFalse(AppStyles.isCodeApp("com.tinyspeck.slackmacgap"))
        XCTAssertFalse(AppStyles.isCodeApp("com.apple.Notes"))
    }
    func testCasualDropsClosingPeriod() {
        let shaped = AppStyles.shape("Sounds good.", style: .casual)
        XCTAssertEqual(shaped.text, "Sounds good")
        XCTAssertTrue(shaped.droppedPeriod)
    }
    func testCasualKeepsPeriodsThatBelong() {
        let abbreviation = AppStyles.shape("See you at 3 p.m.", style: .casual)
        XCTAssertEqual(abbreviation.text, "See you at 3 p.m.")
        XCTAssertFalse(abbreviation.droppedPeriod)
        let question = AppStyles.shape("Are you in?", style: .casual)
        XCTAssertEqual(question.text, "Are you in?")
        XCTAssertFalse(question.droppedPeriod)
        let ellipsis = AppStyles.shape("Wait...", style: .casual)
        XCTAssertEqual(ellipsis.text, "Wait...")
        XCTAssertFalse(ellipsis.droppedPeriod)
        let titled = AppStyles.shape("Meet at Acme Inc.", style: .casual)
        XCTAssertEqual(titled.text, "Meet at Acme Inc.")
        XCTAssertFalse(titled.droppedPeriod)
    }
    func testCasualKeepsTrailingNewline() {
        let shaped = AppStyles.shape("Sounds good.\n", style: .casual)
        XCTAssertEqual(shaped.text, "Sounds good.\n")
        XCTAssertFalse(shaped.droppedPeriod)
    }
    func testCodeLowercasesTitleCaseFirstWord() {
        let command = AppStyles.shape("Git status.", style: .code)
        XCTAssertEqual(command.text, "git status")
        XCTAssertTrue(command.droppedPeriod)
        XCTAssertEqual(AppStyles.shape("API keys rotate.", style: .code).text, "API keys rotate")
        XCTAssertEqual(AppStyles.shape("I think so.", style: .code).text, "I think so")
        XCTAssertEqual(AppStyles.shape("iOS builds finish.", style: .code).text, "iOS builds finish")
        XCTAssertEqual(AppStyles.shape("GitHub pages update.", style: .code).text, "GitHub pages update")
        XCTAssertEqual(AppStyles.shape("I'm here.", style: .code).text, "I'm here")
        XCTAssertEqual(AppStyles.shape("JSON parses.", style: .code).text, "JSON parses")
    }
    func testStandardIsUnchanged() {
        let shaped = AppStyles.shape("Hello.", style: .standard)
        XCTAssertEqual(shaped.text, "Hello.")
        XCTAssertFalse(shaped.droppedPeriod)
    }
}
