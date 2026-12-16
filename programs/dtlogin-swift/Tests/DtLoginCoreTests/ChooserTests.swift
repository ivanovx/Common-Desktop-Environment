import XCTest
@testable import DtLoginCore
#if canImport(Glibc)
import Glibc
#endif

private struct FakeAddresses: HostAddressResolver {
    var table: [String: [UInt8]]
    func ipv4Address(ofHost name: String) -> [UInt8]? { table[name] }
}

final class ChooserTests: XCTestCase {
    func testHexString() {
        XCTAssertEqual(hexString([0, 2, 0x12, 0xab, 0xff]), "000212abff")
        XCTAssertEqual(hexString([]), "")
    }

    func testRegistryUsers() {
        let r = IndirectRegistry(logger: Logger(), now: { 0 })
        XCTAssertTrue(r.remember(client: [1], type: 0))
        XCTAssertTrue(r.remember(client: [1], type: 0))             // повторение: без дубликат
        XCTAssertTrue(r.isIndirect(client: [1], type: 0))
        XCTAssertFalse(r.isIndirect(client: [1], type: 1))
        r.forget(client: [1], type: 0)
        XCTAssertFalse(r.isIndirect(client: [1], type: 0))
        r.forget(client: [1], type: 0)                              // не е грешка
    }

    func testChoiceExpiresAfter15Seconds() {
        var t = 100
        let r = IndirectRegistry(logger: Logger(), now: { t })
        r.registerChoice(client: [1], type: 0, choice: [9])
        t = 115
        XCTAssertEqual(r.indirectChoice(client: [1], type: 0), [9])  // точно 15 с: още важи
        t = 116
        XCTAssertNil(r.indirectChoice(client: [1], type: 0))
    }

    func testChoiceUpdateKeepsOneEntry() {
        var t = 0
        let r = IndirectRegistry(logger: Logger(), now: { t })
        r.registerChoice(client: [1], type: 0, choice: [5])
        t = 10
        r.registerChoice(client: [1], type: 0, choice: [6])
        r.registerChoice(client: [2], type: 0, choice: [7])
        XCTAssertEqual(r.indirectChoice(client: [1], type: 0), [6])
        XCTAssertEqual(r.indirectChoice(client: [2], type: 0), [7])
        t = 20                                                      // първото обновяване е на t=10
        XCTAssertEqual(r.indirectChoice(client: [1], type: 0), [6])
        t = 26
        XCTAssertNil(r.indirectChoice(client: [1], type: 0))
    }

    // MARK: chooser сокет

    private func listener() -> (fd: Int32, port: UInt16) {
        let fd = socket(AF_INET, xdmSockStream, 0)
        var sin = sockaddr_in()
        sin.sin_family = sa_family_t(AF_INET)
        sin.sin_addr.s_addr = UInt32(0x7F000001).bigEndian
        _ = withUnsafePointer(to: &sin) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        listen(fd, 5)
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &sin) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &len) }
        }
        return (fd, UInt16(bigEndian: sin.sin_port))
    }

    private func connect(to port: UInt16) -> Int32 {
        let fd = socket(AF_INET, xdmSockStream, 0)
        var sin = sockaddr_in()
        sin.sin_family = sa_family_t(AF_INET)
        sin.sin_port = port.bigEndian
        sin.sin_addr.s_addr = UInt32(0x7F000001).bigEndian
        _ = withUnsafePointer(to: &sin) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Glibc.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        return fd
    }

    func testProcessChooserSocketRegistersChoice() {
        let (lfd, port) = listener()
        defer { close(lfd) }
        let registry = IndirectRegistry(logger: Logger(), now: { 0 })
        let service = ChooserService(registry: registry, logger: Logger())

        let c = connect(to: port)
        var w = XdmcpWriter()
        w.writeArray8([10, 0, 5, 5]); w.writeCard16(0); w.writeArray8([10, 0, 1, 2])
        _ = w.bytes.withUnsafeBytes { write(c, $0.baseAddress, $0.count) }

        XCTAssertTrue(service.processChooserSocket(listenFd: lfd))
        close(c)
        XCTAssertEqual(registry.indirectChoice(client: [10, 0, 5, 5], type: 0), [10, 0, 1, 2])
    }

    func testSilentClientTimesOutAndGarbageIsIgnored() {
        let (lfd, port) = listener()
        defer { close(lfd) }
        let registry = IndirectRegistry(logger: Logger(), now: { 0 })
        let service = ChooserService(registry: registry, logger: Logger())
        service.readTimeoutMs = 150

        let silent = connect(to: port)
        XCTAssertTrue(service.processChooserSocket(listenFd: lfd))     // не виси безкрайно
        close(silent)

        let junk = connect(to: port)
        _ = [UInt8](arrayLiteral: 0, 9, 1).withUnsafeBytes { write(junk, $0.baseAddress, $0.count) }
        XCTAssertTrue(service.processChooserSocket(listenFd: lfd))
        close(junk)
        XCTAssertNil(registry.indirectChoice(client: [10, 0, 5, 5], type: 0))
    }

    // MARK: команда за chooser

    func testFormatChooserArgument() {
        let addr = NetAddress(family: AF_INET, port: [0x12, 0x34], address: [0, 0, 0, 0])
        XCTAssertEqual(ChooserLauncher.formatChooserArgument(
            chooserAddress: addr, localAddress: [10, 0, 0, 1], logger: Logger()), "000212340a000001")
        XCTAssertNil(ChooserLauncher.formatChooserArgument(
            chooserAddress: nil, localAddress: [10, 0, 0, 1], logger: Logger()))
        XCTAssertNil(ChooserLauncher.formatChooserArgument(
            chooserAddress: NetAddress(family: AF_UNIX, port: [], address: []),
            localAddress: [10, 0, 0, 1], logger: Logger()))
        XCTAssertNil(ChooserLauncher.formatChooserArgument(
            chooserAddress: addr, localAddress: [], logger: Logger()))
    }

    func testMakeCommand() {
        let access2 = AccessControl(
            accessFile: "/x",
            addressResolver: FakeAddresses(table: ["me": [10, 0, 0, 1], "hostA": [10, 0, 1, 1],
                                                   "pc1": [10, 0, 0, 5]]),
            localHostname: "me", registry: IndirectRegistry(logger: Logger(), now: { 0 }),
            logger: Logger())
        access2.load(Array("pc1 CHOOSER hostA BROADCAST\n".utf8))

        let d = DisplayList(logger: Logger()).new(name: "pc1:0", displayClass: nil)!
        var r = DisplayResources()
        r.chooser = "/usr/dt/bin/dtchooser -foo"
        r.authFile = "/var/dt/A"
        r.pmSearchPath = "/pm"
        r.bmSearchPath = "/bm"
        r.setup = "/etc/dt/Xsetup"
        d.resources = r
        d.language = "de_DE"
        d.clientAddr = [10, 0, 0, 5]
        d.connectionType = 0
        d.displayType = DisplayType(location: .foreign, lifetime: .transient, origin: .fromXDMCP)

        let chooserAddr = NetAddress(family: AF_INET, port: [0x12, 0x34], address: [0, 0, 0, 0])
        let cmd = ChooserLauncher.makeCommand(
            display: d, access: access2, chooserAddress: chooserAddr,
            systemEnvironment: ProcessEnvironment(["PATH=/bin"]), languageList: "C de_DE ",
            logger: Logger())!

        XCTAssertEqual(cmd.argv, [
            "/usr/dt/bin/dtchooser", "-foo",
            "-xdmaddress", "000212340a000001",
            "-clientaddress", "0a000005",
            "-connectionType", "0",
            "0a000101", "BROADCAST",
        ])
        XCTAssertEqual(cmd.environment.get("PATH"), "/bin")
        XCTAssertEqual(cmd.environment.get("XAUTHORITY"), "/var/dt/A")
        XCTAssertEqual(cmd.environment.get("XMICONSEARCHPATH"), "/pm")
        XCTAssertEqual(cmd.environment.get("XMICONBMSEARCHPATH"), "/bm")
        XCTAssertEqual(cmd.environment.get("LANG"), "de_DE")
        XCTAssertEqual(cmd.environment.get("LANGLIST"), "C de_DE ")
        XCTAssertEqual(cmd.environment.get("XSETUP"), "/etc/dt/Xsetup")
        XCTAssertEqual(cmd.environment.get("DTXSERVERLOCATION"), "remote")

        d.displayType = DisplayType(location: .local)
        var r2 = d.resources
        r2.langList = "C fr_FR"
        r2.chooser = nil
        d.resources = r2
        XCTAssertNil(ChooserLauncher.makeCommand(
            display: d, access: access2, chooserAddress: chooserAddr,
            systemEnvironment: ProcessEnvironment(), languageList: "", logger: Logger()))
        r2.chooser = "/c"
        d.resources = r2
        let local = ChooserLauncher.makeCommand(
            display: d, access: access2, chooserAddress: nil,
            systemEnvironment: ProcessEnvironment(), languageList: "ignored", logger: Logger())!
        XCTAssertEqual(local.environment.get("DTXSERVERLOCATION"), "local")
        XCTAssertEqual(local.environment.get("LANGLIST"), "C fr_FR")     // ресурсът бие глобалния
        XCTAssertFalse(local.argv.contains("-xdmaddress"))               // няма адрес на chooser сокета
    }
}
