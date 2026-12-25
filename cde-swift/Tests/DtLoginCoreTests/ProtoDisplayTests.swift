import XCTest
@testable import DtLoginCore
#if canImport(Glibc)
import Glibc
#endif

final class ProtoDisplayTests: XCTestCase {
    private let addr = NetAddress(family: AF_INET, port: [0x17, 0x70], address: [10, 0, 0, 5])

    func testNewFindDispose() {
        let list = ProtoDisplayList()
        let p = list.new(address: addr, displayNumber: 2, connectionType: 0,
                         connectionAddress: [10, 0, 0, 5], sessionID: 42, now: 1000)
        XCTAssertTrue(list.find(address: addr, displayNumber: 2) === p)
        XCTAssertNil(list.find(address: addr, displayNumber: 3))
        XCTAssertEqual(p.key.count, 8)

        XCTAssertTrue(list.dispose(p))
        XCTAssertFalse(list.dispose(p))
        XCTAssertNil(list.find(address: addr, displayNumber: 2))
    }

    func testTimeoutBoundary() {
        let list = ProtoDisplayList()
        list.new(address: addr, displayNumber: 1, connectionType: 0,
                 connectionAddress: [], sessionID: 1, now: 1000)

        list.timeout(now: 1000 + protoTimeout)          // точно на границата: остава
        XCTAssertEqual(list.protoDisplays.count, 1)

        list.timeout(now: 1000 + protoTimeout + 1)      // един ден по-късно: маха се
        XCTAssertTrue(list.protoDisplays.isEmpty)
    }

    func testNewPurgesExpired() {
        let list = ProtoDisplayList()
        list.new(address: addr, displayNumber: 1, connectionType: 0,
                 connectionAddress: [], sessionID: 1, now: 1000)
        list.new(address: addr, displayNumber: 2, connectionType: 0,
                 connectionAddress: [], sessionID: 2, now: 1000 + protoTimeout + 5)
        XCTAssertEqual(list.protoDisplays.map(\.displayNumber), [2])
    }
}
