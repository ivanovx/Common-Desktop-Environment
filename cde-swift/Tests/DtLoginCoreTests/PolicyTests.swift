import XCTest
@testable import DtLoginCore

final class PolicyTests: XCTestCase {
    private func policy(xdm: Bool) -> XdmcpPolicy {
        XdmcpPolicy(
            supportsXdmAuth: xdm,
            isValidAuthorization: { $0 == Array("MIT-MAGIC-COOKIE-1".utf8) },
            acceptableDisplayAddress: { addr, _, _ in addr != [10, 0, 0, 66] }
        )
    }

    func testChooseAuthentication() {
        let xdm = Array("XDM-AUTHENTICATION-1".utf8)
        XCTAssertEqual(policy(xdm: true).chooseAuthentication([[1, 2], xdm]), xdm)
        XCTAssertEqual(policy(xdm: false).chooseAuthentication([xdm]), [])
    }

    func testSelectAuthorization() {
        let authn = Array("XDM-AUTHENTICATION-1".utf8)
        let xdmAz = Array("XDM-AUTHORIZATION-1".utf8)
        let mit = Array("MIT-MAGIC-COOKIE-1".utf8)
        XCTAssertEqual(policy(xdm: true).selectAuthorizationTypeIndex(
            authenticationName: authn, authorizationNames: [mit, xdmAz]), 1)
        XCTAssertEqual(policy(xdm: false).selectAuthorizationTypeIndex(
            authenticationName: [], authorizationNames: [[9], mit]), 1)
        XCTAssertEqual(policy(xdm: false).selectAuthorizationTypeIndex(
            authenticationName: [], authorizationNames: [[9]]), -1)
    }

    func testConnectionTypeSkipsLoopback() {
        let p = policy(xdm: false)
        XCTAssertEqual(p.selectConnectionTypeIndex(connectionAddresses: [[127, 0, 0, 1], [10, 0, 0, 5]]), 1)
        XCTAssertEqual(p.selectConnectionTypeIndex(connectionAddresses: [[127, 0, 0, 1]]), 1)
    }

    func testWilling() {
        let p = policy(xdm: false)
        XCTAssertTrue(p.willing(addr: [10, 0, 0, 5], connectionType: 0, opcode: 0).accepted)
        let denied = p.willing(addr: [10, 0, 0, 66], connectionType: 0, opcode: 0)
        XCTAssertFalse(denied.accepted)
        XCTAssertEqual(denied.status, "Display not authorized to connect")
    }
}
