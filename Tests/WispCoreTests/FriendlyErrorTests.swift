import XCTest
@testable import WispCore
final class FriendlyErrorTests: XCTestCase {
    func testMessages() {
        XCTAssertEqual(FriendlyError.message("RecogRejected"), "Apple’s speech service was busy. Try again in a moment.")
        XCTAssertEqual(FriendlyError.message("The operation couldn’t be completed. (com.apple.coreaudio.avfaudio error -10868.)"), "The audio device couldn’t start. Check your sound settings and try again.")
        XCTAssertEqual(FriendlyError.message("Microphone access is off."), "Microphone access is off.")
    }
}
