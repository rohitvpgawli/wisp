// A stand-in for XCTest, which ships only with Xcode. scripts/test-xctest.sh builds Tests/WispCoreTests against it
// and runs every test method, so the Xcode test suite keeps compiling and passing on a Command Line Tools-only Mac.
@_exported import Foundation

public var failures = 0
open class XCTestCase { public required init() {} }
private func report(_ ok: Bool, _ detail: @autoclosure () -> String, _ message: String, _ file: StaticString, _ line: UInt) {
    guard !ok else { return }
    failures += 1
    print("FAIL \(file):\(line) \(detail()) \(message)")
}
public func XCTAssertEqual<T: Equatable>(_ a: @autoclosure () throws -> T, _ b: @autoclosure () throws -> T, _ message: @autoclosure () -> String = "", file: StaticString = #filePath, line: UInt = #line) {
    do { let x = try a(), y = try b(); report(x == y, "\(x) != \(y)", message(), file, line) } catch { report(false, "threw \(error)", message(), file, line) }
}
public func XCTAssertEqual<T: FloatingPoint>(_ a: @autoclosure () throws -> T, _ b: @autoclosure () throws -> T, accuracy: T, _ message: @autoclosure () -> String = "", file: StaticString = #filePath, line: UInt = #line) {
    do { let x = try a(), y = try b(); report(abs(x - y) <= accuracy, "\(x) != \(y) ± \(accuracy)", message(), file, line) } catch { report(false, "threw \(error)", message(), file, line) }
}
public func XCTAssertTrue(_ a: @autoclosure () throws -> Bool, _ message: @autoclosure () -> String = "", file: StaticString = #filePath, line: UInt = #line) {
    report((try? a()) == true, "expected true", message(), file, line)
}
public func XCTAssertFalse(_ a: @autoclosure () throws -> Bool, _ message: @autoclosure () -> String = "", file: StaticString = #filePath, line: UInt = #line) {
    report((try? a()) == false, "expected false", message(), file, line)
}
public func XCTAssertNil(_ a: @autoclosure () throws -> Any?, _ message: @autoclosure () -> String = "", file: StaticString = #filePath, line: UInt = #line) {
    do { let x = try a(); report(x == nil, "\(x.map { "\($0)" } ?? "nil") is not nil", message(), file, line) } catch { report(false, "threw \(error)", message(), file, line) }
}
public func XCTAssertNotNil(_ a: @autoclosure () throws -> Any?, _ message: @autoclosure () -> String = "", file: StaticString = #filePath, line: UInt = #line) {
    report(((try? a()) ?? nil) != nil, "expected a value", message(), file, line)
}
