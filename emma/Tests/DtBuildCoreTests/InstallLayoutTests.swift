@testable import DtBuildCore
import XCTest

final class InstallLayoutTests: XCTestCase {
    func testDefaultsAreConfigures() {
        var l = InstallLayout()
        XCTAssertEqual(l.data, "/usr/dt")
        XCTAssertEqual(l.pam, "/usr/dt/etc/pam.d")
        XCTAssertEqual(l.fontAliasesConf, "/usr/dt/etc/eds/fontaliases")
        XCTAssertEqual(l.fontAliasesData, "/usr/dt/share/eds/fontaliases")
        l.prefix = "/usr"
        XCTAssertEqual(l.pam, "/etc/pam.d")
        l.dataTop = "/usr/share/dt"
        XCTAssertEqual(l.data, "/usr/share/dt")
    }

    func testSessionDefines() {
        let d = TemplateDefines(layout: InstallLayout(), platform: .freebsd, tools: HostTools(),
                                utmpFile: "/var/run/utx.active")
        let session = Dictionary(d.session.map { ($0.name, $0.value) }, uniquingKeysWith: { a, _ in a })
        XCTAssertEqual(session["XPROJECTROOT"], "/usr/local")
        XCTAssertEqual(session["CSRG_BASED"], "1")
        XCTAssertEqual(session["DTSM_CMD1"], "\"/usr/dt/bin/dtaction OpenHomeDir\"")
        XCTAssertEqual(session["UTMP_FLAG"], "-u\\ /var/run/utx.active")
        XCTAssertEqual(d.session.last?.name, "XCOMM")
        // PAMCore does not load the modules of OpenPAM.
        XCTAssertFalse(d.pam(stack: nil).contains { $0.name == "PAM_AUTHENTICATION_MODULE" })
    }

    func testTemplateThroughPreprocessor() throws {
        let dir = NSTemporaryDirectory() + "dtbuild-\(getpid())"
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: dir) }
        let path = dir + "/t.src"
        try "XCOMM made for EDS_INSTALLATION_TOP\n#ifdef linux\nlinux\n#endif\nKORNSHELL /* x */\n"
            .write(toFile: path, atomically: true, encoding: .utf8)
        let d = TemplateDefines(layout: InstallLayout(), platform: .linux, tools: HostTools())
        XCTAssertEqual(String(decoding: try Preprocessor.generate(path, defines: d.session), as: UTF8.self),
                       "# made for /usr/dt\n1\n/bin/ksh \n", "-Dlinux makes the word 1")
        XCTAssertEqual(String(decoding: try Preprocessor.generate(path, defines: d.types, comments: true), as: UTF8.self),
                       "# made for /usr/dt\n/bin/ksh /* x */\n")
    }

    func testSubstitute() {
        let d = TemplateDefines(layout: InstallLayout(), platform: .linux, tools: HostTools())
        XCTAssertEqual(d.substitute("Version @EDS_VERSION_MAJOR@.@EDS_VERSION_MINOR@ in @bindir@, a@b @X@"),
                       "Version 2026.12 in /usr/dt/bin, a@b @X@")
    }
}
