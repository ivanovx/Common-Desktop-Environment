import CDEBus
import Foundation
import XCTest

final class DesktopBusTests: XCTestCase {
    func testNames() {
        XCTAssertEqual(DesktopBus.memberName("Display_Lock"), "Display_Lock")
        XCTAssertEqual(DesktopBus.memberName("Dt-File.Copy"), "Dt_File_Copy")
        XCTAssertEqual(DesktopBus.memberName("3D"), "_3D")
        XCTAssertEqual(DesktopBus.handlerName("DtDtsCache"), "org.cde.Handler.DtDtsCache")
    }

    func testRequests() throws {
        let daemon = try PrivateBus()
        defer { daemon.stop() }
        let server = try DesktopBus()
        let client = try DesktopBus()
        defer { server.close(); client.close() }
        try server.handle(["Test_Edit", "Test_Fail", "Test_Cancel"]) { request in
            switch request.member {
            case "Test_Edit":
                XCTAssertEqual(request.file, "/tmp/f")
                var results = request.arguments
                results[1].bytes = Array(request.arguments[0].text.uppercased().utf8)
                request.reply(results)
            case "Test_Fail": request.fail("not today")
            default: request.fail(canceled: true)
            }
        }
        XCTAssertThrowsError(try client.handle(["Test_Edit"]) { _ in }, "the name is taken")

        func ask(_ op: String, file: String? = nil, _ arguments: [BusArgument] = []) -> Result<[BusArgument], BusError> {
            let done = expectation(description: op)
            nonisolated(unsafe) var answer: Result<[BusArgument], BusError>?
            client.request(op, file: file, arguments) { answer = $0; done.fulfill() }
            wait(for: [done], timeout: 10)
            return answer ?? .failure(.failed("no answer"))
        }
        let edit = ask("Test_Edit", file: "/tmp/f",
                       [BusArgument(type: "string", text: "abc"), BusArgument(type: "string", mode: .output)])
        XCTAssertEqual(try edit.get().map(\.text), ["abc", "ABC"])
        XCTAssertEqual(try edit.get().map(\.mode), [.input, .output])
        XCTAssertEqual(ask("Test_Fail"), .failure(.failed("not today")))
        XCTAssertEqual(ask("Test_Cancel"), .failure(.canceled))
        XCTAssertEqual(ask("Test_Nobody"), .failure(.noHandler("Test_Nobody")))
    }

    func testNotices() throws {
        let daemon = try PrivateBus()
        defer { daemon.stop() }
        let listener = try DesktopBus()
        let sender = try DesktopBus()
        defer { listener.close(); sender.close() }
        let heard = expectation(description: "notice")
        try listener.observe(["DtActivity_Began"]) { op, arguments in
            XCTAssertEqual(op, "DtActivity_Began")
            XCTAssertEqual(arguments.map(\.text), ["x"])
            heard.fulfill()
        }
        _ = listener.uniqueName // the match is in place
        sender.notify("DtActivity_Began", [BusArgument(type: "string", text: "x")])
        wait(for: [heard], timeout: 10)
    }
}

/// A dbus-daemon of its own for the test; skips the test without one.
final class PrivateBus {
    private let process = Process()
    private let saved = ProcessInfo.processInfo.environment["DBUS_SESSION_BUS_ADDRESS"]

    init() throws {
        guard let daemon = ["/usr/bin/dbus-daemon", "/usr/local/bin/dbus-daemon"]
            .first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else { throw XCTSkip("no dbus-daemon") }
        let config = NSTemporaryDirectory() + "cde-test-bus-\(getpid()).conf"
        try """
        <!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN"
         "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
        <busconfig><type>session</type><listen>unix:tmpdir=\(NSTemporaryDirectory())</listen>
        <policy context="default"><allow send_destination="*" eavesdrop="true"/><allow eavesdrop="true"/><allow own="*"/></policy>
        </busconfig>
        """.write(toFile: config, atomically: true, encoding: .utf8)
        let out = Pipe()
        process.executableURL = URL(fileURLWithPath: daemon)
        process.arguments = ["--config-file=" + config, "--nofork", "--nopidfile", "--print-address=1"]
        process.standardOutput = out
        try process.run()
        var line = Data()
        while !line.contains(10) {
            let chunk = out.fileHandleForReading.availableData
            if chunk.isEmpty { break }
            line.append(chunk)
        }
        let address = String(decoding: line, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !address.isEmpty else { throw XCTSkip("dbus-daemon did not start") }
        setenv("DBUS_SESSION_BUS_ADDRESS", address, 1)
    }

    func stop() {
        process.terminate()
        process.waitUntilExit()
        if let saved { setenv("DBUS_SESSION_BUS_ADDRESS", saved, 1) } else { unsetenv("DBUS_SESSION_BUS_ADDRESS") }
    }
}
