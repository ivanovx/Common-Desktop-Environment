import Foundation
import XCTest
@testable import DtSessionSwift

/// The session files, without an X display.
final class SessionFilesTests: XCTestCase {
    private func temporaryFile(_ name: String) -> String {
        let directory = NSTemporaryDirectory() + "dtsession-swift-tests-" + UUID().uuidString
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        return directory + "/" + name
    }

    func testDatabaseRoundTrip() throws {
        let path = temporaryFile("dtsession.db")
        let xsmp = SessionDatabase.XSMPRecord(
            clientID: "1abc", clientHost: "host", program: "dtpad", workingDirectory: "/tmp",
            screenNumber: 0, restartCommand: ["dtpad", "-session", "a b", "line\nbreak", "back\\slash"],
            cloneCommand: ["dtpad"], discardCommand: ["rm", "-f", "/tmp/x"],
            environment: ["LANG=C"], restartHint: 1)
        let proxy = SessionDatabase.ProxyRecord(clientHost: nil, command: ["xterm", "-geometry", "80x24"], screenNumber: 0)
        XCTAssertTrue(SessionDatabase.write(path, xsmpClients: [xsmp], proxyClients: [proxy]))

        let text = try String(contentsOfFile: path, encoding: .utf8)
        XCTAssertTrue(text.hasPrefix("! dtsession.db\n!\n.version: DtSession\n.dtsessionID: 1.0\n!\nProxyClient.PC0: PC0\n"))
        XCTAssertTrue(text.contains("!\nClient.C0: C0\nC0.SessionID: 1abc\n"))
        XCTAssertTrue(text.contains("C0.RestartHint: 1\n"))

        let contents = try XCTUnwrap(SessionDatabase.read(path))
        XCTAssertEqual(contents.version, "DtSession")
        XCTAssertEqual(contents.sessionID, "1.0")
        XCTAssertEqual(contents.xsmpClients, [xsmp])
        XCTAssertEqual(contents.proxyClients, [proxy])
        // No temporary copy is left.
        XCTAssertFalse(FileManager.default.fileExists(atPath: path + "0"))
    }

    func testDatabaseWithoutHeaderIsRejected() {
        let path = temporaryFile("dtsession.db")
        XCTAssertTrue(FileManager.default.createFile(atPath: path, contents: Data("Client.C0: C0\nC0.Program: x\n".utf8)))
        XCTAssertNil(SessionDatabase.read(path))
    }

    /// A file as the C dtsession writes it, values unescaped.
    func testReadsCDatabase() throws {
        let path = temporaryFile("dtsession.db")
        let text = """
        ! dtsession.db
        !
        .version: DtSession
        .dtsessionID: 1.0
        !
        Client.C0: C0
        C0.SessionID: 10c0a80101000171234567800000012340000
        C0.Program: /usr/dt/bin/dtfile
        C0.Cwd: /home/user
        C0.ScreenNum: 0
        C0.RestartCommand.0: /usr/dt/bin/dtfile
        C0.RestartCommand.1: -session
        C0.RestartCommand.2: dtfile_a
        C0.RestartHint: 1

        """
        XCTAssertTrue(FileManager.default.createFile(atPath: path, contents: Data(text.utf8)))
        let record = try XCTUnwrap(SessionDatabase.read(path)?.xsmpClients.first)
        XCTAssertEqual(record.program, "/usr/dt/bin/dtfile")
        XCTAssertEqual(record.restartCommand, ["/usr/dt/bin/dtfile", "-session", "dtfile_a"])
        XCTAssertNil(record.cloneCommand)
        XCTAssertTrue(SessionDatabase.isRestartable(record, database: path))
    }

    func testXrmEscapes() {
        for value in [" leading", "a\\b", "x\ny", "tab\tin", ""] {
            XCTAssertEqual(XrmFile.unescape(Substring(XrmFile.escape(value))), value)
        }
        let parsed = XrmFile.parse("! comment\n#include \"x\"\na.b:\tvalue \\\n continued\nc: \\101\n")
        XCTAssertEqual(parsed.map(\.0), ["a.b", "c"])
        XCTAssertEqual(parsed.first?.1, "value  continued")
        XCTAssertEqual(parsed.last?.1, "A")
    }

    func testLegacySession() {
        let text = """
        # comment
        dtsmcmd -cmd "/usr/dt/bin/dtfile -dir ~ -geometry +700+0"
        dtsmcmd -screen 1 -cmd "xterm"
        dtsmcmd -hints "hint one" -cmd "xclock -update 1 &"
        dtsmcmd -host far -cmd "remote app"
        dtsmcmd -cmd "sh -c \\"echo hi\\""
        other line
        """
        let session = LegacySession.parse(text, screens: 1)
        XCTAssertEqual(session.commands.map(\.arguments), [
            ["/usr/dt/bin/dtfile", "-dir", "~", "-geometry", "+700+0"],
            ["xclock", "-update", "1"],
            ["sh", "-c", "echo hi"],
        ])
        XCTAssertEqual(session.hints[0], ["hint one"])
        XCTAssertEqual(session.remoteCommands, [.init(host: "far", command: "remote app", screen: 0)])
        XCTAssertEqual(LegacySession.hintsProperty(["a", "bc"]), Array("2    \na\nbc\n".utf8))
    }
}
