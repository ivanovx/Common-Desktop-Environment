import Foundation
import PAMCore
import XCTest
@testable import dtlock

final class PasswordCheckerTests: XCTestCase {
    private var directory = ""

    override func setUpWithError() throws {
        directory = NSTemporaryDirectory() + "dtlock-\(getpid())-\(UInt32.random(in: 0..<1 << 30))"
        try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(atPath: directory) }

    private func checker(_ lines: String?) throws -> PasswordChecker {
        if let lines { try lines.write(toFile: directory + "/dtsession", atomically: true, encoding: .utf8) }
        return PasswordChecker(user: "nora", loader: PAMConfigurationLoader(directories: [directory]))
    }

    func testAnswersOfTheModules() throws {
        XCTAssertEqual(try checker("auth required swift:permit\n").check("x") { _ in }, .success)
        XCTAssertNotEqual(try checker("auth required swift:deny\n").check("x") { _ in }, .success)
        XCTAssertNotEqual(try checker("auth required no-such-module.so\n").check("x") { _ in }, .success)
    }

    /// Without the service nobody could unlock the screen.
    func testServiceThatIsMissing() throws {
        XCTAssertFalse(try checker(nil).isAvailable)
        #if os(Linux)
        XCTAssertTrue(try checker("auth required swift:permit\n").isAvailable)
        #endif
        XCTAssertNotEqual(try checker(nil).loader.directories, [])
    }
}
