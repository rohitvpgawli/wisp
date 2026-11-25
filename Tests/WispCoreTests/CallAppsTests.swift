import XCTest
@testable import WispCore

final class CallAppsTests: XCTestCase {
    func testHelpersMapToTheirApp() {
        XCTAssertEqual(CallApps.app(forBundleID: "com.google.Chrome.helper")?.id, "com.google.Chrome")
        XCTAssertEqual(CallApps.app(forBundleID: "com.apple.WebKit.GPU")?.id, "com.apple.Safari")
        XCTAssertEqual(CallApps.app(forBundleID: "com.apple.avconferenced")?.name, "FaceTime")
        XCTAssertEqual(CallApps.app(forBundleID: "ru.keepcoder.Telegram")?.name, "Telegram")
        XCTAssertNil(CallApps.app(forBundleID: "studio.wisp.mac"))
    }

    func testMeetingServicesInTitles() {
        XCTAssertEqual(CallApps.service(inTitle: "Meet - Daily Scrum - Google Chrome"), "Google Meet")
        XCTAssertEqual(CallApps.service(inTitle: "Weekly sync | Microsoft Teams"), "Teams")
        XCTAssertEqual(CallApps.service(inTitle: "Huddle with Priya – Slack"), "Slack")
        XCTAssertNil(CallApps.service(inTitle: "Inbox - Gmail"))
    }

    func testBrowserIsACallOnlyOnAMeetingPage() {
        let chrome = CallApps.app(forBundleID: "com.google.Chrome")!
        XCTAssertEqual(CallApps.call(app: chrome, titles: ["Inbox", "Meet - Standup - Google Chrome"]), "Google Meet")
        XCTAssertNil(CallApps.call(app: chrome, titles: ["ChatGPT"]))
        XCTAssertEqual(CallApps.call(app: chrome, titles: []), "Chrome")
        XCTAssertEqual(CallApps.call(app: CallApps.app(forBundleID: "us.zoom.xos")!, titles: ["x"]), "Zoom")
        XCTAssertEqual(CallApps.question(app: "Google Meet"), "Google Meet call?")
        XCTAssertEqual(CallApps.question(app: "Chrome"), "A call in Chrome?")
    }
}
