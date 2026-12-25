import XCTest
@testable import DtLoginCore
#if canImport(Glibc)
import Glibc
#endif

final class NetAddressTests: XCTestCase {
    func testIPv4() {
        var sin = sockaddr_in()
        sin.sin_family = sa_family_t(AF_INET)
        sin.sin_port = UInt16(6000).bigEndian
        sin.sin_addr.s_addr = UInt32(0x0A000005).bigEndian
        let a = withUnsafePointer(to: &sin) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { NetAddress(sockaddr: $0) }
        }
        XCTAssertEqual(a.address, [10, 0, 0, 5])
        XCTAssertEqual(a.port, [0x17, 0x70])
        XCTAssertEqual(a.xFamily, XFamily.internet)
    }

    func testEqualityIgnoresNothing() {
        let a = NetAddress(family: AF_INET, port: [0, 1], address: [1, 2, 3, 4])
        XCTAssertEqual(a, NetAddress(family: AF_INET, port: [0, 1], address: [1, 2, 3, 4]))
        XCTAssertNotEqual(a, NetAddress(family: AF_INET, port: [0, 2], address: [1, 2, 3, 4]))
    }

    func testUnknownFamily() {
        XCTAssertEqual(NetAddress(family: 9999, port: [], address: []).xFamily, -1)
    }
}
