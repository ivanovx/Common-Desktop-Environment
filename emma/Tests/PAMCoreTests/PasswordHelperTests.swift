import XCTest
@testable import PAMCore
#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

final class PasswordHelperTests: XCTestCase {
    private func read(_ bytes: [UInt8]) -> String? {
        var ends: [Int32] = [0, 0]
        guard pipe(&ends) == 0 else { return nil }
        defer { close(ends[0]) }
        _ = write(ends[1], bytes, bytes.count)
        close(ends[1])
        return PasswordHelper.read(from: ends[0])
    }

    func testPasswordEndsWithAZero() {
        XCTAssertEqual(read(Array("secret".utf8) + [0] + Array("more".utf8)), "secret")
        XCTAssertEqual(read(Array("парола".utf8)), "парола")
        XCTAssertEqual(read([]), "")
        XCTAssertNil(read([UInt8](repeating: 65, count: PasswordHelper.maximumLength + 1)))
        XCTAssertNil(read([0xFF, 0]))
    }

    func testCheck() throws {
        let hash = try XCTUnwrap(PasswordHash.make("secret"))
        XCTAssertEqual(PasswordHelper.check("secret", hash: hash, allowsEmpty: false), .success)
        XCTAssertEqual(PasswordHelper.check("Secret", hash: hash, allowsEmpty: true), .authenticationError)
        XCTAssertEqual(PasswordHelper.check("", hash: "", allowsEmpty: false), .authenticationError)
        XCTAssertEqual(PasswordHelper.check("", hash: "", allowsEmpty: true), .success)
        XCTAssertEqual(PasswordHelper.check("x", hash: "", allowsEmpty: true), .authenticationError)
        for locked in ["!", "*", "!" + hash] { XCTAssertEqual(PasswordHelper.check("secret", hash: locked, allowsEmpty: true), .authenticationError) }
        XCTAssertEqual(PasswordHelper.check("x", hash: nil, allowsEmpty: true), .authInfoUnavailable)
    }

    func testRefusesOthersAndWrongArguments() {
        XCTAssertNotEqual(PasswordHelper.main(["dtcheckpass"]), 0)
        XCTAssertNotEqual(PasswordHelper.main(["dtcheckpass", "somebody-else", "nonull"]), 0)
    }
}
