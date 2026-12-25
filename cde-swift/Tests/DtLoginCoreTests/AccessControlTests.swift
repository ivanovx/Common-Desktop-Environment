import XCTest
@testable import DtLoginCore
#if canImport(Glibc)
import Glibc
#endif

private struct FakeAddresses: HostAddressResolver {
    var table: [String: [UInt8]]
    func ipv4Address(ofHost name: String) -> [UInt8]? { table[name] }
}

private let hostA: [UInt8] = [10, 0, 1, 1]
private let hostB: [UInt8] = [10, 0, 1, 2]
private let me: [UInt8] = [10, 0, 0, 1]
private let pc1: [UInt8] = [10, 0, 2, 1]
private let bad: [UInt8] = [10, 0, 2, 9]

final class AccessControlTests: XCTestCase {
    private let resolver = FakeAddresses(table: [
        "hostA": hostA, "hostB": hostB, "me": me, "pc1": pc1, "badpc": bad,
        "goodpc": [10, 0, 3, 1], "pc2": [10, 0, 2, 2], "next": [10, 0, 2, 3],
    ])

    private func access(_ text: String, file: String? = "/x") -> AccessControl {
        let a = AccessControl(accessFile: file, addressResolver: resolver, localHostname: "me",
                              registry: IndirectRegistry(logger: Logger(), now: { 1000 }),
                              logger: Logger())
        a.load(Array(text.utf8))
        return a
    }

    private func hosts(_ a: AccessControl, _ client: [UInt8]) -> (called: [[UInt8]], local: Bool) {
        var called: [[UInt8]] = []
        let local = a.forEachMatchingIndirectHost(address: client, connectionType: 0) { _, h in
            called.append(h)
        }
        return (called, local)
    }

    // MARK: шаблони

    func testPatternMatch() {
        XCTAssertTrue(PatternMatcher.match("abc", "a*c"))
        XCTAssertTrue(PatternMatcher.match("abc", "a?c"))
        XCTAssertTrue(PatternMatcher.match("abc", "*"))
        XCTAssertTrue(PatternMatcher.match("", "*"))
        XCTAssertTrue(PatternMatcher.match(nil, "*"))
        XCTAssertTrue(PatternMatcher.match("abc", "*b*"))
        XCTAssertTrue(PatternMatcher.match("x.lab.example.com", "*.lab.example.com"))
        XCTAssertFalse(PatternMatcher.match("x.lab.example.org", "*.lab.example.com"))
        XCTAssertFalse(PatternMatcher.match("abc", "a?"))
        XCTAssertTrue(PatternMatcher.match("*", "\\*"))
        XCTAssertFalse(PatternMatcher.match("x", "\\*"))
        XCTAssertFalse(PatternMatcher.match("abc", "abd"))
    }

    func testPatternQuirksAreKept() {
        // след '*' търсенето не успява в края на низа (както в C)
        XCTAssertFalse(PatternMatcher.match("ab", "ab**"))
        XCTAssertFalse(PatternMatcher.match("", "a*"))
    }

    // MARK: лексер и четене

    func testLexerWordsCommentsAndContinuation() {
        var lex = AccessLexer(Array("  one two # c\nthree \\\n four\nfive".utf8))
        XCTAssertEqual(lex.readWord(eofAtEOL: false), "one")
        XCTAssertEqual(lex.readWord(eofAtEOL: true), "two")
        XCTAssertNil(lex.readWord(eofAtEOL: true))               // край на реда
        XCTAssertEqual(lex.readWord(eofAtEOL: false), "three")
        XCTAssertEqual(lex.readWord(eofAtEOL: true), "four")     // продължение
        XCTAssertEqual(lex.readWord(eofAtEOL: true), nil)
        XCTAssertEqual(lex.readWord(eofAtEOL: false), "five")
        XCTAssertNil(lex.readWord(eofAtEOL: false))
    }

    func testParseDatabase() {
        let a = access("""
        # коментар
        %list  hostA hostB
        pc1  hostA CHOOSER
        !badpc hostA
        *.lab.example.com  BROADCAST
        %grp  %list
        pc2 nosuchhost hostB
        nosuchpc hostA hostB
        next hostA
        """)
        let db = a.database
        XCTAssertEqual(db.count, 7)       // записът с неизвестен дисплей е пропуснат

        XCTAssertEqual(db[0].matcher, .alias("%list"))
        XCTAssertEqual(db[0].hosts, [.address(hostA), .address(hostB)])

        XCTAssertEqual(db[1].matcher, .address(type: 0, address: pc1))
        XCTAssertTrue(db[1].chooser)
        XCTAssertEqual(db[1].hosts, [.address(hostA)])

        XCTAssertTrue(db[2].notAllowed)
        XCTAssertEqual(db[3].matcher, .pattern("*.lab.example.com"))
        XCTAssertEqual(db[3].hosts, [.broadcast])
        XCTAssertEqual(db[4].hosts, [.alias("%list")])
        XCTAssertEqual(db[5].hosts, [.address(hostB)])        // неизвестният хост е пропуснат
        XCTAssertEqual(db[6].matcher, .address(type: 0, address: [10, 0, 2, 3]))   // "next" е прочетен
    }

    func testScanMissingFile() {
        let a = AccessControl(accessFile: "/nonexistent/Xaccess", addressResolver: resolver,
                              localHostname: "me", logger: Logger())
        XCTAssertFalse(a.scan())
        XCTAssertTrue(a.database.isEmpty)
        XCTAssertFalse(a.acceptableDisplayAddress(address: pc1, connectionType: 0, opcode: 2))

        XCTAssertTrue(AccessControl(accessFile: nil, addressResolver: resolver, localHostname: "me",
                                    logger: Logger()).scan())
    }

    func testScanReadsFile() {
        let path = "/tmp/dtlogin-access-\(getpid())"
        let fd = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
        writeAll(fd: fd, "pc1 hostA\n")
        close(fd)
        defer { unlink(path) }

        let a = AccessControl(accessFile: path, addressResolver: resolver, localHostname: "me",
                              logger: Logger())
        XCTAssertTrue(a.scan())
        XCTAssertEqual(a.database.count, 1)
    }

    // MARK: индиректни заявки

    func testIndirectHosts() {
        let a = access("""
        pc1  hostA hostB
        pc2  me hostA
        """)
        var r = hosts(a, pc1)
        XCTAssertEqual(r.called, [hostA, hostB])
        XCTAssertFalse(r.local)

        r = hosts(a, [10, 0, 2, 2])                      // pc2: локалният хост е в списъка
        XCTAssertEqual(r.called, [hostA])
        XCTAssertTrue(r.local)

        r = hosts(a, [9, 9, 9, 9])
        XCTAssertTrue(r.called.isEmpty)
        XCTAssertFalse(r.local)
    }

    func testIndirectAliasesAndDepthLimit() {
        let a = access("""
        %list hostA hostB
        pc1 %list
        %loop %loop
        pc2 %loop
        """)
        XCTAssertEqual(hosts(a, pc1).called, [hostA, hostB])
        XCTAssertEqual(hosts(a, [10, 0, 2, 2]).called, [])    // самоотнасящ се псевдоним: без безкраен цикъл
    }

    func testNegatedEntryDecides() {
        let a = access("""
        !badpc hostA
        *.lab.example.com hostB
        """)
        a.clientHostname = { _, _ in "badpc.lab.example.com" }
        XCTAssertEqual(hosts(a, bad).called, [])               // първото съвпадение е забрана
        XCTAssertEqual(hosts(a, [1, 2, 3, 4]).called, [hostB]) // шаблонът по име
    }

    func testChooserFlow() {
        let a = access("""
        *.lab.example.com CHOOSER hostA BROADCAST
        """)
        a.clientHostname = { _, _ in "x.lab.example.com" }
        let client: [UInt8] = [10, 0, 5, 5]

        XCTAssertTrue(a.useChooser(address: client, connectionType: 0))
        var r = hosts(a, client)
        XCTAssertEqual(r.called, [])
        XCTAssertTrue(r.local)                                  // още няма избор: обслужва локалният

        var chooserHosts: [[UInt8]] = []
        a.forEachChooserHost(address: client, connectionType: 0) { chooserHosts.append($1) }
        XCTAssertEqual(chooserHosts, [hostA, Array("BROADCAST".utf8)])

        a.registry.registerChoice(client: client, type: 0, choice: hostB)
        XCTAssertFalse(a.useChooser(address: client, connectionType: 0))
        r = hosts(a, client)
        XCTAssertEqual(r.called, [hostB])
        XCTAssertFalse(r.local)

        a.registry.registerChoice(client: client, type: 0, choice: me)   // избрал е локалния хост
        r = hosts(a, client)
        XCTAssertEqual(r.called, [])
        XCTAssertTrue(r.local)
    }

    func testChooserHostsIncludeLocalWhenListed() {
        let a = access("pc1 CHOOSER hostA me")
        var seen: [[UInt8]] = []
        a.forEachChooserHost(address: pc1, connectionType: 0) { seen.append($1) }
        XCTAssertEqual(seen, [hostA, me])
    }

    // MARK: директни заявки

    func testAcceptableDisplayAddress() {
        let a = access("""
        goodpc
        !badpc
        *.lab.example.com
        pc1 hostA
        """)
        func ok(_ addr: [UInt8], op: Int = 2) -> Bool {
            a.acceptableDisplayAddress(address: addr, connectionType: 0, opcode: op)
        }
        XCTAssertTrue(ok([10, 0, 3, 1]))
        XCTAssertFalse(ok(bad))
        XCTAssertFalse(ok([7, 7, 7, 7]))
        a.clientHostname = { _, _ in "z.lab.example.com" }
        XCTAssertTrue(ok([7, 7, 7, 7]))
        a.clientHostname = { _, _ in nil }
        XCTAssertFalse(ok(pc1))                                       // pc1 е само за индиректни заявки
        XCTAssertTrue(ok(pc1, op: Int(XdmcpOpcode.indirectQuery.rawValue)))

        let open = access("goodpc", file: nil)
        XCTAssertTrue(open.acceptableDisplayAddress(address: bad, connectionType: 0, opcode: 2))
    }

    func testLocalAddressIsCachedAndEmptyWhenUnknown() {
        let known = access("")
        XCTAssertEqual(known.localAddress, me)
        let unknown = AccessControl(accessFile: nil, addressResolver: FakeAddresses(table: [:]),
                                    localHostname: "ghost", logger: Logger())
        XCTAssertEqual(unknown.localAddress, [])
    }

    func testIndirectClientRegistryThroughProtocol() {
        let a = access("")
        a.rememberIndirectClient(address: pc1, connectionType: 0)
        XCTAssertTrue(a.isIndirectClient(address: pc1, connectionType: 0))
        a.forgetIndirectClient(address: pc1, connectionType: 0)
        XCTAssertFalse(a.isIndirectClient(address: pc1, connectionType: 0))
    }
}
