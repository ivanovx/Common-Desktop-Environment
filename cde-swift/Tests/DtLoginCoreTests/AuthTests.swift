import XCTest
@testable import DtLoginCore

final class AuthTests: XCTestCase {
    func testGenerateLengthAndVariation() throws {
        let a = try generateAuthData(count: 16)
        let b = try generateAuthData(count: 16)
        XCTAssertEqual(a.count, 16)
        XCTAssertNotEqual(a, b)
        XCTAssertEqual(try generateAuthData(count: 0), [])
    }

    func testMitAuth() throws {
        let name = Array("MIT-MAGIC-COOKIE-1".utf8)
        let auth = try MitAuth.makeAuth(name: name)
        XCTAssertEqual(auth.family, 65535)
        XCTAssertEqual(auth.name, name)
        XCTAssertEqual(auth.data.count, MitAuth.dataLength)
    }
}
