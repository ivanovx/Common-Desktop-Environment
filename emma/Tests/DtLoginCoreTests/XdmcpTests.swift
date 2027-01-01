import XCTest
@testable import DtLoginCore
#if canImport(Glibc)
import Glibc
#endif

// MARK: фалшиви зависимости

private final class FakeTransport: DatagramTransport {
    var inbox: [(data: [UInt8], from: NetAddress)] = []
    var sent: [(data: [UInt8], to: NetAddress)] = []
    func receive() -> (data: [UInt8], from: NetAddress)? {
        inbox.isEmpty ? nil : inbox.removeFirst()
    }
    func send(_ data: [UInt8], to: NetAddress) -> Bool { sent.append((data, to)); return true }
}

private final class FakeAccess: XdmcpAccess {
    var remembered: [[UInt8]] = []
    var forgotten: [[UInt8]] = []
    var indirect = false
    var chooser = false
    var hosts: [(UInt16, [UInt8])] = []
    var localAsWell = false
    func rememberIndirectClient(address: [UInt8], connectionType: UInt16) { remembered.append(address) }
    func forgetIndirectClient(address: [UInt8], connectionType: UInt16) { forgotten.append(address) }
    func isIndirectClient(address: [UInt8], connectionType: UInt16) -> Bool { indirect }
    func useChooser(address: [UInt8], connectionType: UInt16) -> Bool { chooser }
    func forEachMatchingIndirectHost(address: [UInt8], connectionType: UInt16,
                                     _ body: (UInt16, [UInt8]) -> Void) -> Bool {
        for h in hosts { body(h.0, h.1) }
        return localAsWell
    }
}

private final class FakeHost: XdmcpHost {
    var started: [ManagedDisplay] = []
    var stopped: [ManagedDisplay] = []
    func startDisplay(_ d: ManagedDisplay) { started.append(d) }
    func stopDisplay(_ d: ManagedDisplay) { stopped.append(d) }
    func setProtoDisplayAuthorization(_ pdpy: ProtoDisplay, authorizationName: [UInt8]) {
        pdpy.xdmcpAuthorization = XAuth(family: 65535, address: [], number: [],
                                        name: authorizationName, data: [9, 9])
    }
}

private struct FakeResolver: HostResolver {
    var table: [[UInt8]: String] = [:]
    func hostName(forIPv4 address: [UInt8]) -> String? { table[address] }
}

private let client = NetAddress(family: AF_INET, port: [0x17, 0x70], address: [10, 0, 0, 5])

private func parse(_ data: [UInt8]) -> (XdmcpHeader, XdmcpReader) {
    var r = XdmcpReader(data)
    let h = r.readHeader()!
    return (h, r)
}

final class XdmcpTests: XCTestCase {
    private var transport = FakeTransport()
    private var access = FakeAccess()
    private var host = FakeHost()
    private var displays = DisplayList(logger: Logger())
    private var protos = ProtoDisplayList()

    private func service(accept: Bool = true, resolver: FakeResolver = FakeResolver()) -> XdmcpService {
        transport = FakeTransport(); access = FakeAccess(); host = FakeHost()
        displays = DisplayList(logger: Logger()); protos = ProtoDisplayList()
        let policy = XdmcpPolicy(supportsXdmAuth: false,
                                 isValidAuthorization: { $0 == Array("MIT-MAGIC-COOKIE-1".utf8) },
                                 acceptableDisplayAddress: { _, _, _ in accept })
        let svc = XdmcpService(logger: Logger(), displays: displays, protoDisplays: protos,
                               policy: policy, access: access, host: host, transport: transport,
                               resolver: resolver, localHostname: "box.example.com",
                               removeDomainname: true, now: { 1000 })
        svc.registerHostname("mypc")
        return svc
    }

    private func deliver(_ svc: XdmcpService, _ packet: [UInt8], from: NetAddress = client) {
        transport.inbox.append((packet, from))
        svc.processRequestSocket()
    }

    private func requestPacket(types: [UInt16] = [0], addresses: [[UInt8]] = [[10, 0, 0, 5]],
                               authzNames: [[UInt8]] = [], displayNumber: UInt16 = 0) -> [UInt8] {
        XdmcpWriter.packet(.request) {
            $0.writeCard16(displayNumber)
            $0.writeArray16(types)
            $0.writeArrayOfArray8(addresses)
            $0.writeArray8([]); $0.writeArray8([])
            $0.writeArrayOfArray8(authzNames)
            $0.writeArray8(Array("x".utf8))
        }
    }

    // MARK: кодек

    func testWireRoundTrip() {
        let packet = XdmcpWriter.packet(.accept) {
            $0.writeCard32(0x01020304)
            $0.writeArray8([7, 8])
            $0.writeArray16([1, 513])
            $0.writeArrayOfArray8([[1], [], [2, 3]])
        }
        XCTAssertEqual(Array(packet[0..<6]), [0, 1, 0, 8, 0, 23])
        var (h, r) = parse(packet)
        XCTAssertEqual(h, XdmcpHeader(version: 1, opcode: 8, length: 23))
        XCTAssertEqual(r.readCard32(), 0x01020304)
        XCTAssertEqual(r.readArray8(), [7, 8])
        XCTAssertEqual(r.readArray16(), [1, 513])
        XCTAssertEqual(r.readArrayOfArray8(), [[1], [], [2, 3]])
        XCTAssertEqual(r.remaining, 0)
        XCTAssertNil(r.readCard8())
    }

    func testReaderRejectsTruncatedInput() {
        var r = XdmcpReader([0, 5, 1, 2])          // ARRAY8 с дължина 5, но само 2 байта
        XCTAssertNil(r.readArray8())
        var h = XdmcpReader([0, 1, 0])
        XCTAssertNil(h.readHeader())
    }

    // MARK: Query

    func testQueryGetsWilling() {
        let svc = service()
        deliver(svc, XdmcpWriter.packet(.query) { $0.writeArrayOfArray8([]) })

        XCTAssertEqual(transport.sent.count, 1)
        var (h, r) = parse(transport.sent[0].data)
        XCTAssertEqual(h.opcode, XdmcpOpcode.willing.rawValue)
        XCTAssertEqual(r.readArray8(), [])
        XCTAssertEqual(r.readArray8().map { String(decoding: $0, as: UTF8.self) }, "mypc")
        let status = String(decoding: r.readArray8() ?? [], as: UTF8.self)
        XCTAssertTrue(status.hasPrefix("Willing to Manage"))
        XCTAssertEqual(transport.sent[0].to, client)
        XCTAssertEqual(access.forgotten, [[10, 0, 0, 5]])
    }

    func testUnwillingOnlyForDirectQuery() {
        let svc = service(accept: false)
        deliver(svc, XdmcpWriter.packet(.query) { $0.writeArrayOfArray8([]) })
        XCTAssertEqual(transport.sent.count, 1)
        var (h, r) = parse(transport.sent[0].data)
        XCTAssertEqual(h.opcode, XdmcpOpcode.unwilling.rawValue)
        _ = r.readArray8()
        XCTAssertEqual(String(decoding: r.readArray8() ?? [], as: UTF8.self),
                       "Display not authorized to connect")

        transport.sent = []
        deliver(svc, XdmcpWriter.packet(.broadcastQuery) { $0.writeArrayOfArray8([]) })
        XCTAssertTrue(transport.sent.isEmpty)
    }

    func testMalformedAndWrongVersionAreIgnored() {
        let svc = service()
        var bad = XdmcpWriter.packet(.query) { $0.writeArrayOfArray8([]) }
        bad[5] = 9                                    // грешна дължина
        deliver(svc, bad)
        var wrong = XdmcpWriter.packet(.query) { $0.writeArrayOfArray8([]) }
        wrong[1] = 2                                  // версия 2
        deliver(svc, wrong)
        deliver(svc, [1, 2])                          // къс датаграм
        XCTAssertTrue(transport.sent.isEmpty)
    }

    // MARK: Indirect / Forward

    func testIndirectForwardsAndAnswersForLocalHost() {
        let svc = service()
        access.hosts = [(0, [10, 0, 0, 9])]
        access.localAsWell = true
        deliver(svc, XdmcpWriter.packet(.indirectQuery) { $0.writeArrayOfArray8([]) })

        XCTAssertEqual(access.remembered, [[10, 0, 0, 5]])
        XCTAssertEqual(transport.sent.count, 2)

        let forward = transport.sent[0]
        XCTAssertEqual(forward.to, NetAddress(family: AF_INET, port: [0, 177], address: [10, 0, 0, 9]))
        var (h, r) = parse(forward.data)
        XCTAssertEqual(h.opcode, XdmcpOpcode.forwardQuery.rawValue)
        XCTAssertEqual(r.readArray8(), [10, 0, 0, 5])
        XCTAssertEqual(r.readArray8(), [0x17, 0x70])

        XCTAssertEqual(parse(transport.sent[1].data).0.opcode, XdmcpOpcode.willing.rawValue)
    }

    func testForwardQueryAnswersTheRealClient() {
        let svc = service()
        let server = NetAddress(family: AF_INET, port: [0, 177], address: [10, 0, 0, 2])
        deliver(svc, XdmcpWriter.packet(.forwardQuery) {
            $0.writeArray8([10, 0, 0, 5]); $0.writeArray8([0x17, 0x70]); $0.writeArrayOfArray8([])
        }, from: server)

        XCTAssertEqual(transport.sent.count, 1)
        XCTAssertEqual(transport.sent[0].to, client)
        XCTAssertEqual(parse(transport.sent[0].data).0.opcode, XdmcpOpcode.willing.rawValue)

        transport.sent = []
        deliver(svc, XdmcpWriter.packet(.forwardQuery) {          // грешна дължина на порта
            $0.writeArray8([10, 0, 0, 5]); $0.writeArray8([1]); $0.writeArrayOfArray8([])
        }, from: server)
        XCTAssertTrue(transport.sent.isEmpty)
    }

    // MARK: Request / Manage

    func testRequestAccepted() {
        let svc = service()
        deliver(svc, requestPacket())

        XCTAssertEqual(transport.sent.count, 1)
        var (h, r) = parse(transport.sent[0].data)
        XCTAssertEqual(h.opcode, XdmcpOpcode.accept.rawValue)
        XCTAssertEqual(r.readCard32(), 16_000_001)          // (1000 & 0x7fff) * 16000 + 1
        XCTAssertEqual(protos.protoDisplays.count, 1)
        XCTAssertEqual(protos.protoDisplays[0].connectionAddress, [10, 0, 0, 5])
    }

    func testRequestWithAuthorizationReturnsCookie() {
        let svc = service()
        let name = Array("MIT-MAGIC-COOKIE-1".utf8)
        deliver(svc, requestPacket(authzNames: [[1, 2], name]))

        var (h, r) = parse(transport.sent[0].data)
        XCTAssertEqual(h.opcode, XdmcpOpcode.accept.rawValue)
        _ = r.readCard32(); _ = r.readArray8(); _ = r.readArray8()
        XCTAssertEqual(r.readArray8(), name)
        XCTAssertEqual(r.readArray8(), [9, 9])
    }

    func testRequestDeclines() {
        func reason(_ svc: XdmcpService, _ packet: [UInt8]) -> String? {
            transport.sent = []
            deliver(svc, packet)
            guard let s = transport.sent.first else { return nil }
            var (h, r) = parse(s.data)
            XCTAssertEqual(h.opcode, XdmcpOpcode.decline.rawValue)
            return String(decoding: r.readArray8() ?? [], as: UTF8.self)
        }
        let svc = service()
        XCTAssertEqual(reason(svc, requestPacket(types: [], addresses: [])), "No valid address")
        // всички адреси са loopback: в C това четеше извън масива
        XCTAssertEqual(reason(svc, requestPacket(addresses: [[127, 0, 0, 1]])), "No valid address")
        XCTAssertEqual(reason(svc, requestPacket(authzNames: [[1, 2]])), "No valid authorization")
        XCTAssertTrue(protos.protoDisplays.isEmpty)          // отхвърленият protoDisplay се маха
    }

    func testManageStartsDisplay() {
        let svc = service(resolver: FakeResolver(table: [[10, 0, 0, 5]: "pc.example.com"]))
        deliver(svc, requestPacket(displayNumber: 3))
        transport.sent = []

        deliver(svc, XdmcpWriter.packet(.manage) {
            $0.writeCard32(16_000_001); $0.writeCard16(3); $0.writeArray8(Array("Class".utf8))
        })

        XCTAssertEqual(host.started.count, 1)
        let d = host.started[0]
        XCTAssertEqual(d.name, "pc:3")                        // домейнът е махнат
        XCTAssertEqual(d.displayClass, "Class")
        XCTAssertEqual(d.displayType, DisplayType(location: .foreign, lifetime: .transient,
                                                  origin: .fromXDMCP))
        XCTAssertEqual(d.sessionID, 16_000_001)
        XCTAssertEqual(d.from, client)
        XCTAssertEqual(d.clientAddr, [10, 0, 0, 5])
        XCTAssertTrue(protos.protoDisplays.isEmpty)
        XCTAssertTrue(transport.sent.isEmpty)
        XCTAssertTrue(displays.find(name: "pc:3") === d)
    }

    func testManageUsesChooserForIndirectClient() {
        let svc = service()
        access.indirect = true
        access.chooser = true
        deliver(svc, requestPacket())
        deliver(svc, XdmcpWriter.packet(.manage) {
            $0.writeCard32(16_000_001); $0.writeCard16(0); $0.writeArray8([])
        })
        XCTAssertTrue(host.started[0].useChooser)
        XCTAssertNil(host.started[0].displayClass)
        XCTAssertEqual(host.started[0].name, "10.0.0.5:0")      // няма обратно разрешаване
        XCTAssertEqual(access.forgotten.last, [10, 0, 0, 5])
    }

    func testManageReplacesExistingDisplay() {
        let svc = service(resolver: FakeResolver(table: [[10, 0, 0, 5]: "box.example.com"]))
        let old = displays.new(name: ":2", displayClass: nil)!
        deliver(svc, requestPacket(displayNumber: 2))
        deliver(svc, XdmcpWriter.packet(.manage) {
            $0.writeCard32(16_000_001); $0.writeCard16(2); $0.writeArray8([])
        })
        XCTAssertEqual(host.stopped.count, 1)
        XCTAssertTrue(host.stopped[0] === old)
        XCTAssertEqual(host.started[0].name, ":2")              // локалният хост: само ":N"
    }

    func testManageRefusesUnknownSessionAndIgnoresDuplicate() {
        let svc = service()
        deliver(svc, XdmcpWriter.packet(.manage) {
            $0.writeCard32(77); $0.writeCard16(0); $0.writeArray8([])
        })
        var (h, r) = parse(transport.sent[0].data)
        XCTAssertEqual(h.opcode, XdmcpOpcode.refuse.rawValue)
        XCTAssertEqual(r.readCard32(), 77)

        // вече пусната сесия със същия номер: без отговор
        transport.sent = []
        let d = displays.new(name: "x:0", displayClass: nil)!
        d.displayType = DisplayType(location: .foreign, lifetime: .transient, origin: .fromXDMCP)
        d.from = client
        d.displayNumber = 0
        d.sessionID = 55
        deliver(svc, XdmcpWriter.packet(.manage) {
            $0.writeCard32(55); $0.writeCard16(0); $0.writeArray8([])
        })
        XCTAssertTrue(transport.sent.isEmpty)
    }

    // MARK: KeepAlive

    func testKeepAlive() {
        let svc = service()
        let d = displays.new(name: "x:0", displayClass: nil)!
        d.sessionID = 42
        d.status = .running

        deliver(svc, XdmcpWriter.packet(.keepAlive) { $0.writeCard16(0); $0.writeCard32(42) })
        var (h, r) = parse(transport.sent[0].data)
        XCTAssertEqual(h.opcode, XdmcpOpcode.alive.rawValue)
        XCTAssertEqual(r.readCard8(), 1)
        XCTAssertEqual(r.readCard32(), 42)

        transport.sent = []
        deliver(svc, XdmcpWriter.packet(.keepAlive) { $0.writeCard16(0); $0.writeCard32(99) })
        var (_, r2) = parse(transport.sent[0].data)
        XCTAssertEqual(r2.readCard8(), 0)
        XCTAssertEqual(r2.readCard32(), 0)
    }

    func testSendFailed() {
        let svc = service()
        let d = displays.new(name: "x:0", displayClass: nil)!
        d.from = client
        d.sessionID = 5
        svc.sendFailed(d, reason: "boom")
        var (h, r) = parse(transport.sent[0].data)
        XCTAssertEqual(h.opcode, XdmcpOpcode.failed.rawValue)
        XCTAssertEqual(r.readCard32(), 5)
        XCTAssertEqual(String(decoding: r.readArray8() ?? [], as: UTF8.self),
                       "Session 5 failed for display x:0: boom")
    }

    // MARK: имена

    func testNetworkAddressToName() {
        let resolver = FakeResolver(table: [
            [10, 0, 0, 1]: "box.example.com", [10, 0, 0, 2]: "pc.example.com",
            [10, 0, 0, 3]: "far.other.org", [10, 0, 0, 4]: ".bad",
        ])
        let svc = service(resolver: resolver)
        func name(_ a: [UInt8]) -> String? {
            svc.networkAddressToName(connectionType: 0, address: a, displayNumber: 1)
        }
        XCTAssertEqual(name([10, 0, 0, 1]), ":1")
        XCTAssertEqual(name([10, 0, 0, 2]), "pc:1")
        XCTAssertEqual(name([10, 0, 0, 3]), "far.other.org:1")
        XCTAssertEqual(name([10, 0, 0, 4]), "10.0.0.4:1")
        XCTAssertEqual(name([10, 0, 0, 9]), "10.0.0.9:1")
        XCTAssertNil(svc.networkAddressToName(connectionType: 6, address: [1, 2, 3, 4], displayNumber: 1))
        XCTAssertNil(svc.networkAddressToName(connectionType: 0, address: [1, 2], displayNumber: 1))

        svc.removeDomainname = false
        XCTAssertEqual(name([10, 0, 0, 2]), "pc.example.com:1")
    }

    func testSessionIDStartsFromTime() {
        let svc = service()
        deliver(svc, requestPacket(displayNumber: 1))
        deliver(svc, requestPacket(displayNumber: 2))
        XCTAssertEqual(protos.protoDisplays.map(\.sessionID), [16_000_002, 16_000_001])
    }
}

// MARK: истински сокети

final class XdmcpSocketTests: XCTestCase {
    private func bindLoopback() -> (fd: Int32, address: NetAddress) {
        let fd = socket(AF_INET, xdmSockDgram, 0)
        var sin = sockaddr_in()
        sin.sin_family = sa_family_t(AF_INET)
        sin.sin_addr.s_addr = UInt32(0x7F000001).bigEndian
        _ = withUnsafePointer(to: &sin) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        var storage = sockaddr_storage()
        var len = socklen_t(MemoryLayout<sockaddr_storage>.size)
        _ = withUnsafeMutablePointer(to: &storage) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &len) }
        }
        let address = withUnsafePointer(to: &storage) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { NetAddress(sockaddr: $0) }
        }
        var tv = timeval(tv_sec: 2, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        return (fd, address)
    }

    func testUDPTransportLoopback() {
        let (a, target) = bindLoopback()
        let (b, _) = bindLoopback()
        defer { close(a); close(b) }

        XCTAssertTrue(UDPTransport(fd: b).send([1, 2, 3], to: target))
        let got = UDPTransport(fd: a).receive()
        XCTAssertEqual(got?.data, [1, 2, 3])
        XCTAssertEqual(got?.from.address, [127, 0, 0, 1])
        XCTAssertEqual(got?.from.family, AF_INET)
    }

    func testSendToUnsupportedFamilyFails() {
        let (fd, _) = bindLoopback()
        defer { close(fd) }
        XCTAssertFalse(UDPTransport(fd: fd).send([1], to: NetAddress(family: AF_UNIX, port: [], address: [1])))
    }

    func testWellKnownSockets() {
        // свободен порт: вързваме 0, четем го и го освобождаваме
        let (probe, addr) = bindLoopback()
        let portBytes = addr.port
        close(probe)
        let port = Int(portBytes[0]) << 8 | Int(portBytes[1])

        var registered: String?
        let sockets = XdmcpSockets(logger: Logger())
        sockets.createWellKnownSockets(requestPort: port, localHostname: "h") { registered = $0 }
        defer { sockets.destroyWellKnownSockets() }

        XCTAssertTrue(sockets.anyWellKnownSockets)
        XCTAssertNotEqual(sockets.xdmcpFd, -1)
        XCTAssertNotEqual(sockets.chooserFd, -1)
        XCTAssertEqual(registered, "h")
        XCTAssertNotEqual(sockets.chooserAddress()?.port, [0, 0])

        XCTAssertEqual(sockets.pollReadable(timeout: 0).xdmcp, false)

        let (sender, _) = bindLoopback()
        defer { close(sender) }
        let to = NetAddress(family: AF_INET, port: portBytes, address: [127, 0, 0, 1])
        XCTAssertTrue(UDPTransport(fd: sender).send([5], to: to))
        XCTAssertTrue(sockets.pollReadable(timeout: 2).xdmcp)

        sockets.destroyWellKnownSockets()
        XCTAssertFalse(sockets.anyWellKnownSockets)
    }

    func testPortZeroCreatesNothing() {
        let sockets = XdmcpSockets(logger: Logger())
        sockets.createWellKnownSockets(requestPort: 0, localHostname: "h") { _ in XCTFail() }
        XCTAssertFalse(sockets.anyWellKnownSockets)
        XCTAssertEqual(sockets.pollReadable(timeout: 0).xdmcp, false)
    }
}
