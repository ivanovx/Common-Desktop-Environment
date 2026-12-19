import Foundation
import XCTest
@testable import DtAppGathering
@testable import DtChildMonitor
@testable import DtMessageText
@testable import DtSearchPaths

final class DtToolsTests: XCTestCase {
    private var home = ""

    override func setUpWithError() throws {
        home = URL(fileURLWithPath: NSTemporaryDirectory()).resolvingSymlinksInPath().path + "/dttools-\(UUID().uuidString)"
        try FileManager.default.createDirectory(atPath: home, withIntermediateDirectories: true)
    }

    override func tearDown() {
        _ = chmod(home + "/var/appconfig/appmanager/s", 0o755)
        try? FileManager.default.removeItem(atPath: home)
    }

    // MARK: dtdspmsg

    private func text(_ message: String, _ arguments: [String] = [], escapes: Bool = true) -> (String, MessageTextError?) {
        let text = MessageText(Array(message.utf8), arguments: arguments.map { Array($0.utf8) }, hasEscapes: escapes)
        return (String(decoding: text.output, as: UTF8.self), text.failure)
    }

    func testMessageText() {
        XCTAssertEqual(text(#"a\tb\n\x41\101\q\x4"#).0, "a\tb\nAAqx4")
        XCTAssertEqual(text(#"\777"#).0, "777")
        XCTAssertEqual(text(#"a\n"#, escapes: false).0, #"a\n"#)
        XCTAssertEqual(text("100%% %s of %ld", ["ten", "20"]).0, "100% ten of 20")
        XCTAssertEqual(text("%2$s %1$s", ["a", "b"]).0, "b a")
        XCTAssertEqual(text("%12$s", (1...12).map(String.init)).0, "12")
        XCTAssertEqual(text("%s %1$s", ["a"]).1, .mixedOrder)
        XCTAssertEqual(text("%1s", ["a"]).1, .missingDollar)
        XCTAssertEqual(text("%s%s", ["a"]).1, .noArgument)
        XCTAssertEqual(text("%d", ["a"]).1, .unknownConversion)
        XCTAssertEqual(text("%").1, .noArgument)
    }

    func testMessageRequest() {
        XCTAssertEqual(MessageRequest(["-s", "3", "cat", "7", "text", "a", "b"])?.set, 3)
        let second = MessageRequest(["cat", "-s", "3", "7", "text", "a", "b"])
        XCTAssertEqual(second?.set, 3)
        XCTAssertEqual(second?.message, 7)
        XCTAssertEqual(second?.arguments, ["a", "b"])
        XCTAssertNil(MessageRequest(["cat"]))
        XCTAssertNil(MessageRequest(["-s", "3", "cat"]))
    }

    // MARK: dtsearchpath

    private func paths(_ arguments: [String] = [], _ variables: [String: String] = [:], existing: Set<String>? = nil) -> [String: String] {
        let environment = ["CDE_INSTALLATION_TOP": "/usr/dt", "CDE_CONFIGURATION_TOP": "/etc/dt"].merging(variables) { $1 }
        let paths = SearchPaths(options: SearchPathOptions(arguments, shell: "/bin/bash")!, environment: environment, home: "/home/u",
                                isDirectory: { existing?.contains($0) ?? !$0.contains("%") })
        return Dictionary(uniqueKeysWithValues: paths.variables.map { ($0.name, $0.value) })
    }

    func testDefaultSearchPaths() {
        let paths = paths(["-ksh"], ["DTUSERSESSION": "u-host-0"])
        XCTAssertEqual(paths["DTAPPSEARCHPATH"], "/home/u/.dt/appmanager:/etc/dt/appconfig/appmanager/%L:"
            + "/etc/dt/appconfig/appmanager/C:/usr/dt/appconfig/appmanager/%L:/usr/dt/appconfig/appmanager/C")
        XCTAssertEqual(paths["DTDATABASESEARCHPATH"], "/home/u/.dt/types,/etc/dt/appconfig/types/%L,/etc/dt/appconfig/types/C,"
            + "/usr/dt/appconfig/types/%L,/usr/dt/appconfig/types/C")
        XCTAssertTrue(paths["XMICONSEARCHPATH"]!.hasPrefix(
            "/home/u/.dt/icons/%B%M.pm:/home/u/.dt/icons/%B%M.bm:/home/u/.dt/icons/%B:/etc/dt/appconfig/icons/%L/%B%M.pm:"))
        XCTAssertTrue(paths["XMICONBMSEARCHPATH"]!.hasPrefix("/home/u/.dt/icons/%B%M.bm:/home/u/.dt/icons/%B%M.pm:"))
        XCTAssertTrue(paths["DTHELPSEARCHPATH"]!.hasPrefix(
            "/home/u/.dt/help/u-host-0/%H:/home/u/.dt/help/u-host-0/%H.sdl:/home/u/.dt/help/u-host-0/%H.hv:/home/u/.dt/help/%H:"))
        XCTAssertEqual(paths["DTINFOLIBSEARCHPATH"],
                       "/etc/dt/infolib/%L/%I.dti:/etc/dt/infolib/C/%I.dti:/usr/dt/infolib/%L/%I.dti:/usr/dt/infolib/C/%I.dti")
        XCTAssertEqual(paths["MANPATH"], "/usr/dt/man:/usr/share/man:/usr/contrib/man:/usr/local/man")
    }

    func testApplicationServersAndDirectories() {
        let variables = ["DTSPSYSAPPHOSTS": "server:,/opt/app", "DTSPUSERAPPHOSTS": "/home/u/app", "DTSPSYSICON": "/opt/allicons"]
        let paths = paths([], variables)
        XCTAssertEqual(paths["DTAPPSEARCHPATH"]!.split(separator: ":").filter { $0.hasSuffix("/C") || $0.contains(".dt") }, [
            "/home/u/app/appmanager/C", "/home/u/.dt/appmanager", "/etc/dt/appconfig/appmanager/C",
            "/nfs/server/etc/dt/appconfig/appmanager/C", "/opt/app/appmanager/C", "/usr/dt/appconfig/appmanager/C",
        ])
        // The host stays for the actions that run there.
        XCTAssertTrue(paths["DTDATABASESEARCHPATH"]!.contains(",server:/etc/dt/appconfig/types/%L,"))
        XCTAssertTrue(paths["XMICONSEARCHPATH"]!.contains(":/opt/allicons/%B%M.pm:"))
        XCTAssertTrue(paths["XMICONSEARCHPATH"]!.contains(":/opt/app/icons/%L/%B%M.pm:"))
        // The administrator can put the local host last.
        let last = self.paths([], ["DTSPSYSAPPHOSTS": "/opt/app,localhost:"])["DTAPPSEARCHPATH"]!
        XCTAssertLessThan(last.range(of: "/opt/app/")!.lowerBound, last.range(of: "/etc/dt/")!.lowerBound)
    }

    func testOnlyWhatExistsAndNoGrowth() {
        let existing: Set = ["/home/u/.dt", "/home/u/.dt/types", "/usr/dt/appconfig", "/usr/dt/appconfig/types",
                             "/usr/dt/appconfig/types/C", "/usr/dt/appconfig/icons", "/my/icons"]
        let once = paths([], ["XMICONSEARCHPATH": "/my/icons"], existing: existing)
        XCTAssertEqual(once["DTDATABASESEARCHPATH"], "/home/u/.dt/types,/usr/dt/appconfig/types/%L,/usr/dt/appconfig/types/C")
        XCTAssertEqual(once["XMICONSEARCHPATH"], "/usr/dt/appconfig/icons/%L/%B%M.pm:/usr/dt/appconfig/icons/%L/%B%M.bm:"
            + "/usr/dt/appconfig/icons/%L/%B:/my/icons/%B%M.pm:/my/icons/%B%M.bm:/my/icons/%B")
        XCTAssertTrue(paths(["-o"], existing: [])["DTHELPSEARCHPATH"]!.contains("/etc/dt/appconfig/help/C/%H"))
    }

    func testSearchPathCommands() {
        func commands(_ arguments: [String]) -> String {
            SearchPaths(options: SearchPathOptions(arguments, shell: nil)!, environment: ["DTMANPATH": "/my man;ls"], home: "/h",
                        isDirectory: { $0.hasPrefix("/my") }).commands
        }
        XCTAssertTrue(commands([]).hasSuffix("MANPATH='/my man;ls';\nexport MANPATH;\n"))
        XCTAssertTrue(commands(["-csh"]).hasSuffix("setenv MANPATH '/my man;ls';\n"))
        XCTAssertNil(SearchPathOptions(["-u"], shell: nil))
        XCTAssertNil(SearchPathOptions(["-x"], shell: nil))
    }

    // MARK: dtappgather

    func testGathering() throws {
        for path in ["/a/Games", "/f/bg_BG/Tools", "/f/bg_BG/Games", "/f/C/Tools", "/f/C/Extra"] {
            try FileManager.default.createDirectory(atPath: home + path, withIntermediateDirectories: true)
        }
        let top = home + "/var", own = top + "/appconfig/appmanager/s"
        func gather(_ language: String, retains: Bool = false) throws -> [String] {
            try AppGathering.prepare(top: top, session: "s", user: nil, group: getgid())
            try AppGathering.gather(into: own, path: "\(home)/a:\(home)/f/%L:\(home)/f/C:\(home)/none", language: language,
                                    factory: home + "/f", retains: retains)
            return AppGathering.entries(of: own)
        }
        func target(_ name: String) throws -> String { try FileManager.default.destinationOfSymbolicLink(atPath: own + "/" + name) }
        XCTAssertEqual(try gather("bg_BG"), ["Games", "Tools"])
        XCTAssertEqual(try target("Games"), home + "/a/Games")
        XCTAssertEqual(try target("Tools"), home + "/f/bg_BG/Tools")
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: own)[.posixPermissions] as? Int, 0o555)
        XCTAssertEqual(try gather("C"), ["Extra", "Games", "Tools"])
        // Cleaning does not go through the links.
        XCTAssertTrue(FileManager.default.fileExists(atPath: home + "/f/bg_BG/Tools"))

        // With -r the links that are still good stay and the dead go.
        try FileManager.default.removeItem(atPath: home + "/a/Games")
        XCTAssertEqual(try gather("bg_BG", retains: true), ["Extra", "Games", "Tools"])
        XCTAssertEqual(try target("Games"), home + "/f/bg_BG/Games")
    }

    func testSessionNamesAndLinksInTheWay() throws {
        XCTAssertEqual(AppGathering.sessionName("u-host-0"), "u-host-0")
        for name in [nil, "", "..", ".", "a/b"] { XCTAssertEqual(AppGathering.sessionName(name), AppGathering.sharedSession) }
        let link = home + "/var/appconfig/appmanager/s"
        try FileManager.default.createDirectory(atPath: home + "/var/appconfig/appmanager", withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: home)
        XCTAssertThrowsError(try AppGathering.prepare(top: home + "/var", session: "s", user: nil, group: getgid()))
        try FileManager.default.removeItem(atPath: link)
    }

    // MARK: dtexec

    func testMonitorOptions() {
        let options = MonitorOptions(["-open", "3", "-ttprocid", "1.X_y 01_7_2", "-tmp", "/a", "-tmp", "/b", "ls", "-open"])
        XCTAssertEqual(options?.lingering, .ifShorter(3))
        XCTAssertEqual(options?.caller?.procid, "1.X_y 01")
        XCTAssertEqual(options?.caller?.invocation, 7)
        XCTAssertEqual(options?.caller?.child, 2)
        XCTAssertEqual(options?.temporaryFiles, ["/a", "/b"])
        XCTAssertEqual(options?.command, ["ls", "-open"])
        XCTAssertNil(MonitorOptions(["-ttprocid", "x_0_2", "ls"])?.caller)
        XCTAssertNil(MonitorOptions(["-h"]))
        XCTAssertNil(MonitorOptions(["-open"]))
    }
}
