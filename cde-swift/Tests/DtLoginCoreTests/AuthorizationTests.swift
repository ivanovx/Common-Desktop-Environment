import XCTest
@testable import DtLoginCore
#if canImport(Glibc)
import Glibc
#endif

private struct FakeInterfaces: NetworkInterfaces {
    var addresses: [[UInt8]]
    func ipv4Addresses() -> [[UInt8]] { addresses }
}

private let cookieName = Array("MIT-MAGIC-COOKIE-1".utf8)

final class AuthorizationTests: XCTestCase {
    private var root = ""
    private var paths: [String] = []        // за изтриване (в обратен ред)

    override func setUp() {
        var template = Array("/tmp/dtlogin-auth-XXXXXX".utf8CString)
        root = template.withUnsafeMutableBufferPointer {
            String(cString: mkdtemp($0.baseAddress!)!)
        }
    }

    override func tearDown() {
        func removeTree(_ path: String) {
            if let dir = opendir(path) {
                while let e = readdir(dir) {
                    let name = withUnsafePointer(to: &e.pointee.d_name) {
                        $0.withMemoryRebound(to: CChar.self, capacity: 256) { String(cString: $0) }
                    }
                    if name == "." || name == ".." { continue }
                    removeTree(path + "/" + name)
                }
                closedir(dir)
                rmdir(path)
            } else {
                unlink(path)
            }
        }
        removeTree(root)
    }

    private func display(_ name: String = ":0") -> ManagedDisplay {
        DisplayList(logger: Logger()).new(name: name, displayClass: nil)!
    }

    private func makeAuthorization() -> Authorization {
        let a = Authorization(authDir: root, logger: Logger())
        a.requiredOwnerUID = getuid()
        return a
    }

    private func mode(_ path: String) -> mode_t {
        var st = stat()
        XCTAssertEqual(stat(path, &st), 0)
        return st.st_mode & 0o777
    }

    // MARK: Xauthority формат

    func testXauthFileRoundTrip() {
        let a = XAuth(family: 256, address: Array("host".utf8), number: [0x30], name: cookieName,
                      data: [1, 2, 3])
        let b = XAuth(family: 0, address: [10, 0, 0, 1], number: [0x31], name: cookieName, data: [])
        let bytes = XauthFile.encode(a) + XauthFile.encode(b)
        XCTAssertEqual(Array(XauthFile.encode(a).prefix(4)), [1, 0, 0, 4])
        XCTAssertEqual(XauthFile.decodeAll(bytes), [a, b])
        XCTAssertEqual(XauthFile.decodeAll(bytes + [0, 1, 0]), [a, b])    // откъснат край се игнорира
        XCTAssertNil(XauthFile.read(path: root + "/missing"))
    }

    func testLock() {
        let file = root + "/.Xauthority"
        var slept: [Int] = []
        XCTAssertEqual(XauLock.lock(file, retries: 1, timeout: 2, dead: 10, sleeper: { slept.append($0) }),
                       .success)
        XCTAssertEqual(access(file + "-l", F_OK), 0)

        // вторият опит не успява и чака
        XCTAssertEqual(XauLock.lock(file, retries: 2, timeout: 3, dead: 10, sleeper: { slept.append($0) }),
                       .timeout)
        XCTAssertEqual(slept, [3, 3])

        XauLock.unlock(file)
        XCTAssertNotEqual(access(file + "-l", F_OK), 0)
        XCTAssertNotEqual(access(file + "-c", F_OK), 0)
        XCTAssertEqual(XauLock.lock(file, retries: 1, timeout: 0, dead: 10, sleeper: { _ in }), .success)
        XauLock.unlock(file)
    }

    func testStaleLockIsBroken() {
        let file = root + "/.Xauthority"
        for suffix in ["-c", "-l"] {
            close(open(file + suffix, O_CREAT | O_WRONLY, 0o600))
        }
        // ctime не може да се състари от тест, затова dead = -1 значи "всяко заключване е старо"
        XCTAssertEqual(XauLock.lock(file, retries: 1, timeout: 0, dead: -1, sleeper: { _ in }), .success)
        XauLock.unlock(file)
    }

    // MARK: Authorization

    func testValidAndGenerate() {
        let a = makeAuthorization()
        XCTAssertTrue(a.isValid(cookieName))
        XCTAssertFalse(a.isValid(Array("XDM-AUTHORIZATION-1".utf8)))
        let auth = a.generate(name: cookieName)
        XCTAssertEqual(auth?.data.count, 16)
        XCTAssertEqual(auth?.family, 65535)
        XCTAssertNil(a.generate(name: Array("NOPE".utf8)))
    }

    func testSetProtoDisplayAuthorization() {
        let a = makeAuthorization()
        let p = ProtoDisplayList().new(address: NetAddress(family: AF_INET, port: [0, 1], address: [1, 2, 3, 4]),
                                       displayNumber: 0, connectionType: 0, connectionAddress: [],
                                       sessionID: 1)
        a.setProtoDisplayAuthorization(p, authorizationName: cookieName)
        XCTAssertEqual(p.fileAuthorization?.name, cookieName)
        XCTAssertNil(p.xdmcpAuthorization)

        a.setProtoDisplayAuthorization(p, authorizationName: Array("NOPE".utf8))
        XCTAssertNil(p.fileAuthorization)
    }

    func testCleanUpFileName() {
        XCTAssertEqual(Authorization.cleanUpFileName("host/dom-ain:0", maxLength: 255), "host_dom.ain:0")
        XCTAssertEqual(Authorization.cleanUpFileName("abcdef", maxLength: 4), "abc")
        XCTAssertEqual(Authorization.cleanUpFileName("", maxLength: 4), "")
    }

    func testMakeServerAuthFileCreatesSecureDirectories() {
        let a = makeAuthorization()
        let d = display("pc/1-x:0")
        XCTAssertTrue(a.makeServerAuthFile(d))
        let path = d.resources.authFile!
        XCTAssertTrue(path.hasPrefix(root + "/authdir/authfiles/Apc_1.x:0-"))
        XCTAssertEqual(path.count, (root + "/authdir/authfiles/Apc_1.x:0-").count + 6)
        XCTAssertEqual(mode(root + "/authdir"), 0o700)
        XCTAssertEqual(mode(root + "/authdir/authfiles"), 0o700)
        XCTAssertEqual(mode(path), 0o600)
    }

    func testLooseAuthdirModeIsTightened() {
        mkdir(root + "/authdir", 0o755)
        let a = makeAuthorization()
        XCTAssertTrue(a.makeServerAuthFile(display()))
        XCTAssertEqual(mode(root + "/authdir"), 0o700)
    }

    func testClientAuthFileIsUsedAsIs() {
        let d = display()
        d.clientAuthFile = "/custom/Xauth"
        XCTAssertTrue(makeAuthorization().makeServerAuthFile(d))
        XCTAssertEqual(d.resources.authFile, "/custom/Xauth")
    }

    func testMissingAuthDirFails() {
        let a = Authorization(authDir: nil, logger: Logger())
        XCTAssertFalse(a.makeServerAuthFile(display()))
    }

    func testSetLocalAuthorizationWritesFile() {
        let a = makeAuthorization()
        let d = display()
        var r = DisplayResources()
        r.authNames = ["MIT-MAGIC-COOKIE-1", "UNKNOWN-AUTH"]
        d.resources = r

        a.setLocalAuthorization(d)
        XCTAssertEqual(d.authorizations.count, 1)
        let path = d.resources.authFile!
        XCTAssertEqual(mode(path), 0o600)
        XCTAssertEqual(XauthFile.read(path: path), d.authorizations)

        // повторно извикване: нови ключове, същият файл се презаписва
        let first = d.authorizations[0].data
        a.setLocalAuthorization(d)
        XCTAssertNotEqual(d.authorizations[0].data, first)
        XCTAssertEqual(XauthFile.read(path: d.resources.authFile!)?.count, 1)
    }

    func testSaveSkipsEmptyDataAndSetAuthorizationSkipsUnsupported() {
        let a = makeAuthorization()
        let d = display()
        let empty = XAuth(family: 65535, address: [], number: [], name: cookieName, data: [])
        let real = XAuth(family: 65535, address: [], number: [], name: cookieName, data: [7])
        XCTAssertTrue(a.saveServerAuthorizations(d, auths: [empty, real]))
        XCTAssertEqual(XauthFile.read(path: d.resources.authFile!), [real])

        d.authorizations = [real, XAuth(family: 65535, address: [], number: [],
                                        name: Array("SUN-DES-1".utf8), data: [1])]
        var given: [[UInt8]] = []
        a.setAuthorization(d) { name, data in given.append(name + data) }
        XCTAssertEqual(given, [cookieName + [7]])
    }

    // MARK: потребителска авторизация

    private func userAuth(_ interfaces: [[UInt8]] = [[192, 168, 1, 5], [127, 0, 0, 1]]) -> UserAuthorization {
        let u = UserAuthorization(interfaces: FakeInterfaces(addresses: interfaces),
                                  hostname: { "myhost" }, logger: Logger())
        u.sleeper = { _ in }
        return u
    }

    private func cookieAuth(_ byte: UInt8 = 9) -> XAuth {
        XAuth(family: 65535, address: [], number: [], name: cookieName, data: [UInt8](repeating: byte, count: 16))
    }

    private var context: UserAuthContext {
        UserAuthContext(home: root, userAuthDir: root, uid: getuid(), gid: getgid())
    }

    func testAuthNumber() {
        XCTAssertEqual(UserAuthorization.authNumber(for: "host:10.1", current: []), Array("10".utf8))
        XCTAssertEqual(UserAuthorization.authNumber(for: ":0", current: []), Array("0".utf8))
        XCTAssertEqual(UserAuthorization.authNumber(for: "nocolon", current: [1]), [1])
    }

    func testSetUserAuthorizationLocalDisplay() {
        let d = display(":0")
        d.authorizations = [cookieAuth()]

        XCTAssertNil(userAuth().set(display: d, context: context))      // стандартният файл

        let file = root + "/.Xauthority"
        let entries = XauthFile.read(path: file)!
        XCTAssertEqual(entries.map(\.family), [0, 256])
        XCTAssertEqual(entries[0].address, [192, 168, 1, 5])            // loopback е пропуснат
        XCTAssertEqual(entries[1].address, Array("myhost".utf8))
        XCTAssertTrue(entries.allSatisfy { $0.number == Array("0".utf8) && $0.name == cookieName })
        XCTAssertEqual(mode(file), 0o600)
        for leftover in ["-c", "-l", "-n"] {
            XCTAssertNotEqual(access(file + leftover, F_OK), 0, leftover)
        }
    }

    func testSetUserAuthorizationKeepsForeignEntriesAndReplacesDuplicates() {
        let file = root + "/.Xauthority"
        let foreign = XAuth(family: 0, address: [8, 8, 8, 8], number: [0x31], name: cookieName, data: [5])
        let stale = XAuth(family: 256, address: Array("myhost".utf8), number: [0x30], name: cookieName, data: [0])
        let fd = open(file, O_WRONLY | O_CREAT | O_TRUNC, 0o640)
        writeBytes(fd: fd, XauthFile.encode(foreign) + XauthFile.encode(stale))
        close(fd)

        let d = display(":0")
        d.authorizations = [cookieAuth(1)]
        userAuth().set(display: d, context: context)

        let entries = XauthFile.read(path: file)!
        XCTAssertEqual(entries.count, 3)                               // 2 нови + чуждият
        XCTAssertEqual(entries.last, foreign)
        XCTAssertEqual(entries.filter { $0.family == 256 }.first?.data, [UInt8](repeating: 1, count: 16))
        XCTAssertEqual(mode(file), 0o640)                              // правата на стария файл

        userAuth().remove(display: d, home: root)
        XCTAssertEqual(XauthFile.read(path: file), [foreign])
    }

    func testRemoteDisplayUsesPeerAddress() {
        let d = display("pc:3.0")
        d.displayType = DisplayType(location: .foreign, lifetime: .transient, origin: .fromXDMCP)
        d.peer = NetAddress(family: AF_INET, port: [0, 1], address: [10, 0, 0, 5])
        d.authorizations = [cookieAuth()]

        userAuth().set(display: d, context: context)
        let entries = XauthFile.read(path: root + "/.Xauthority")!
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries[0].family, 0)
        XCTAssertEqual(entries[0].address, [10, 0, 0, 5])
        XCTAssertEqual(entries[0].number, Array("3".utf8))

        let noPeer = display("x:1")
        noPeer.displayType = DisplayType(location: .foreign)
        noPeer.authorizations = [cookieAuth()]
        userAuth().set(display: noPeer, context: context)
        XCTAssertEqual(XauthFile.read(path: root + "/.Xauthority")?.count, 1)   // нищо ново
    }

    func testBusyLockFallsBackToBackupFile() {
        let file = root + "/.Xauthority"
        close(open(file + "-c", O_CREAT | O_WRONLY, 0o600))
        close(open(file + "-l", O_CREAT | O_WRONLY, 0o600))        // чуждо, пресно заключване

        let d = display(":0")
        d.authorizations = [cookieAuth()]
        let path = userAuth().set(display: d, context: context)

        XCTAssertNotNil(path)
        XCTAssertTrue(path!.hasPrefix(root + "/.Xauth"))
        XCTAssertEqual(XauthFile.read(path: path!)?.count, 2)
        XCTAssertEqual(access(file + "-l", F_OK), 0)                // чуждото заключване не е пипано
    }

    func testNoHomeAndNoBackupGivesUp() {
        let d = display(":0")
        d.authorizations = [cookieAuth()]
        let ctx = UserAuthContext(home: nil, userAuthDir: nil, uid: getuid(), gid: getgid())
        XCTAssertNil(userAuth().set(display: d, context: ctx))

        let empty = display(":1")
        XCTAssertNil(userAuth().set(display: empty, context: context))       // няма авторизации
    }
}
