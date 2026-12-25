import Foundation
import XCTest
@testable import PAMCore

/// Истински C модул и истинска C програма, компилирани със заглавията на
/// пакета и пуснати върху libpam-swift.so.
final class CABITests: PAMTestCase {
    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    private static let fixtures = root.appendingPathComponent("Tests/PAMCoreTests/Fixtures").path
    private static let library: String? = {
        // Тестовата програма е до продуктите на пакета.
        var directory = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath().deletingLastPathComponent()
        for _ in 0..<4 {
            let path = directory.appendingPathComponent("libpam-swift.so").path
            if FileManager.default.fileExists(atPath: path) { return path }
            directory.deleteLastPathComponent()
        }
        return nil
    }()

    @discardableResult
    private func command(_ arguments: [String]) throws -> (status: Int32, output: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }

    private func compile(_ source: String, _ output: String, _ options: [String]) throws -> String {
        guard try command(["cc", "--version"]).status == 0 else { throw XCTSkip("няма C компилатор") }
        let path = directory + "/" + output
        // Заглавията се инсталират като <security/...>.
        let result = try command(["cc", "-Wall", "-Werror", "-I\(Self.root.path)/Sources/Platform/CDEAuth/Include",
                                  "\(Self.fixtures)/\(source)", "-o", path] + options)
        XCTAssertEqual(result.status, 0, result.output)
        return path
    }

    private func client(_ arguments: [String]) throws -> String {
        guard let library = Self.library else { throw XCTSkip("libpam-swift.so не е построена") }
        let folder = (library as NSString).deletingLastPathComponent
        let program = try compile("client.c", "client", [library, "-Wl,-rpath,\(folder)"])
        let result = try command([program, directory] + arguments)
        XCTAssertEqual(result.status, 0, result.output)
        return result.output
    }

    func testEveryLibpamSymbolIsExported() throws {
        guard let library = Self.library else { throw XCTSkip("libpam-swift.so не е построена") }
        let exported = Set(try command(["nm", "-D", "--defined-only", library]).output
            .split(separator: "\n").compactMap { $0.split(separator: " ").last.map(String.init) })
        guard let system = ["/lib/x86_64-linux-gnu/libpam.so.0", "/lib/aarch64-linux-gnu/libpam.so.0", "/lib64/libpam.so.0"]
            .first(where: FileManager.default.fileExists(atPath:)) else { throw XCTSkip("няма системна libpam") }
        let wanted = try command(["nm", "-D", "--defined-only", system]).output.split(separator: "\n")
            .filter { $0.contains(" T ") }
            .compactMap { $0.split(separator: " ").last?.prefix { $0 != "@" } }.map(String.init)
            .filter { $0.hasPrefix("pam_") }
        XCTAssertGreaterThan(wanted.count, 30)
        XCTAssertEqual(wanted.filter { !exported.contains($0) }, [])
    }

    func testNativeModuleAndClient() throws {
        let module = try compile("module.c", "pam_fixture.so", ["-shared", "-fPIC"])
        write("svc", """
            auth required \(module) user password item env prompt syslog rows data
            account required pam_fixture_missing.so
            session [default=ignore] pam_fixture_missing.so
            session required swift:permit
            password required swift:deny
            """)
        let output = try client(["svc", "ivan", "secret", "auth", "cred", "acct", "open", "close", "passwd"])
        XCTAssertEqual(output, """
            start=0
            tty=0
            secret=29
            auth=0 Success
            cred=0 Success
            acct=28 Module is unknown
            open=0 Success
            close=0 Success
            passwd=20 Authentication token manipulation error
            env FROM_MODULE=yes
            end=0
            after=4

            """)
        XCTAssertTrue(try client(["svc", "ivan", "wrong", "auth"]).contains("auth=7 "))
    }

    /// Истинските модули на Linux-PAM, свързани със системната libpam.so.0.
    func testSystemModules() throws {
        guard PAMModuleLoader.locate("pam_unix.so") != nil, PAMModuleLoader.locate("pam_env.so") != nil else {
            throw XCTSkip("няма модули на Linux-PAM")
        }
        write("environment", "FROM_ENV=\"two words\"\n")
        write("common", "auth [success=1 default=ignore] pam_succeed_if.so quiet uid >= 0\nauth requisite pam_deny.so\nauth required pam_permit.so\n")
        write("svc", """
            auth required pam_env.so envfile=\(directory)/environment conffile=/dev/null
            @include common
            auth optional pam_echo.so hello %u
            account required pam_unix.so
            account required pam_localuser.so
            session required pam_umask.so umask=027
            session optional pam_unix.so
            """)
        let user = String(cString: getpwuid(getuid())!.pointee.pw_name)
        let output = try client(["svc", user, "none", "auth", "cred", "acct", "open", "close"])
        for line in ["message=hello \(user)", "auth=0 Success", "cred=0 Success", "acct=0 Success", "open=0 Success",
                     "close=0 Success", "env FROM_ENV=two words", "end=0"] {
            XCTAssertTrue(output.contains(line + "\n"), "липсва \(line) в:\n\(output)")
        }
        // Грешна парола през истинския pam_unix (и unix_chkpwd).
        write("svc", "auth required pam_unix.so nodelay\n")
        XCTAssertTrue(try client(["svc", user, "surely-not-the-password", "auth"]).contains("auth=7 "))
    }
}
