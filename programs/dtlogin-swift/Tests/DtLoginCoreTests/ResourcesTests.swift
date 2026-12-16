import XCTest
@testable import DtLoginCore
#if canImport(Glibc)
import Glibc
#endif

final class ResourcesTests: XCTestCase {
    private var root = ""
    private var created: [String] = []

    override func setUp() {
        var template = Array("/tmp/dtlogin-res-XXXXXX".utf8CString)
        root = template.withUnsafeMutableBufferPointer {
            String(cString: mkdtemp($0.baseAddress!)!)
        }
        mkdir("\(root)/etc", 0o755)
        mkdir("\(root)/etc/config", 0o755)
    }

    override func tearDown() {
        for f in created { unlink(f) }
        rmdir("\(root)/etc/config")
        rmdir("\(root)/etc")
        rmdir(root)
    }

    private func write(_ path: String, _ text: String) {
        let fd = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
        writeAll(fd: fd, text)
        close(fd)
        created.append(path)
    }

    private func makeLoader(argv: [String], logPath: String? = nil) -> ResourceLoader {
        var d = ResourceDefaults()
        d.paths.configurationTop = "\(root)/etc"
        d.paths.installationTop = "\(root)/usr"
        d.paths.dataTop = "\(root)/usr"
        d.paths.logfilesTop = "\(root)/var"
        let logger = Logger(config: LogConfig(errorLogFile: logPath))
        return ResourceLoader(argv: argv, defaults: d, logger: logger)
    }

    private let configText = #"""
    Dtlogin.servers: Xservers
    Dtlogin*session: /opt/mysession
    Dtlogin.requestPort: 1177
    Dtlogin.lockPidFile: off
    Dtlogin.errorLogSize: 20
    Dtlogin._0.openDelay: 9
    Dtlogin*language: de_DE
    Dtlogin*resources: Xresources.%L
    """#

    func testDaemonResources() {
        write("\(root)/etc/config/Xconfig", configText)
        write("\(root)/etc/config/Xservers", ":0 local X\n")
        let log = "\(root)/log"
        created.append(log)

        let loader = makeLoader(argv: ["dtlogin", "-nodaemon", "-udpPort", "2000", "stray"],
                                logPath: log)
        loader.systemTimeZone = { "UTC" }
        loader.initResources()
        loader.loadDMResources()
        let c = loader.config

        XCTAssertEqual(c.configFile, "\(root)/etc/config/Xconfig")
        XCTAssertEqual(c.requestPort, 2000)          // командният ред бие файла
        XCTAssertFalse(c.lockPidFile)
        XCTAssertEqual(c.errorLogSize, 20)
        XCTAssertEqual(c.servers, "\(root)/etc/config/Xservers")
        XCTAssertFalse(c.daemonMode)
        XCTAssertTrue(c.autoRescan)                  // по подразбиране "true"
        XCTAssertEqual(c.wakeupInterval, 10)
        XCTAssertEqual(c.timeZone, "UTC")
        XCTAssertEqual(c.authDir, "\(root)/var")
        XCTAssertEqual(c.keyFile, "\(root)/etc/Xkeys")
        XCTAssertTrue(c.sessionSet)
        XCTAssertEqual(c.logConfig.errorLogSize, 20)

        let text = String(decoding: readFileBytes(log) ?? [], as: UTF8.self)
        XCTAssertTrue(text.contains("Extra arguments on command line: \"stray\""))
    }

    func testDisplayResources() {
        write("\(root)/etc/config/Xconfig", configText)
        write("\(root)/etc/config/Xresources.C", "x\n")

        let loader = makeLoader(argv: ["dtlogin"])
        loader.environment = { _ in "en_US" }
        loader.initResources()

        let r = loader.loadDisplayResources(displayName: ":0", displayClass: nil)
        XCTAssertEqual(r.openDelay, 9)               // Dtlogin._0.openDelay
        XCTAssertEqual(r.serverAttempts, 1)
        XCTAssertTrue(r.grabServer)
        XCTAssertFalse(r.terminateServer)
        XCTAssertEqual(r.authNames, ["MIT-MAGIC-COOKIE-1"])
        XCTAssertEqual(r.session, "/opt/mysession")
        XCTAssertEqual(r.language, "de_DE")          // ресурсът бие LANG
        // de_DE липсва: пада към C, но се връща оригиналното име с %L
        XCTAssertEqual(r.resources, "\(root)/etc/config/Xresources.%L")

        var cur = DisplayResources()
        cur.language = "fr_FR"
        XCTAssertEqual(loader.loadDisplayResources(displayName: ":0", displayClass: nil,
                                                   current: cur).language, "fr_FR")
    }

    func testAppNameFallsBackToDisplayManager() {
        write("\(root)/etc/config/Xconfig", "DisplayManager.servers: Xservers\n")
        let loader = makeLoader(argv: ["dtlogin"])
        loader.initResources()
        XCTAssertEqual(loader.appName, "DisplayManager")
    }

    func testMissingConfigFileIsReportedOnlyWhenRequested() {
        let log = "\(root)/log"
        created.append(log)
        let loader = makeLoader(argv: ["dtlogin", "-config", "/nonexistent/Xconfig"], logPath: log)
        loader.initResources()
        let text = String(decoding: readFileBytes(log) ?? [], as: UTF8.self)
        XCTAssertTrue(text.contains("Can not open configuration file /nonexistent/Xconfig"))
    }

    func testFullFileName() {
        write("\(root)/etc/config/Xsetup", "#!/bin/sh\n")
        let loader = makeLoader(argv: ["dtlogin"])
        XCTAssertEqual(loader.fullFileName("/abs", mode: .plain), "/abs")
        XCTAssertEqual(loader.fullFileName("Xsetup", mode: .plain), "\(root)/etc/config/Xsetup")
        XCTAssertNil(loader.fullFileName("missing", mode: .plain))
        XCTAssertEqual(loader.fullFileName(":0 local X", mode: .servers), ":0 local X")
        XCTAssertNil(loader.fullFileName(nil, mode: .plain))
    }

    func testExpandLangAndCleanUpName() {
        XCTAssertEqual(ResourceLoader.expandLang("r.%L|%l|%t|%c|%%", "de_DE.ISO8859-1"),
                       "r.de_DE.ISO8859-1|de|DE|ISO8859-1|%")
        XCTAssertEqual(cleanUpName("host.dom:0", maxLength: 512), "host_dom_0")
        XCTAssertEqual(cleanUpName("abcdef", maxLength: 4), "abc")
    }

    func testValueConversions() {
        XCTAssertEqual(ResourceValue.int("  42abc"), 42)
        XCTAssertEqual(ResourceValue.int("-7"), -7)
        XCTAssertEqual(ResourceValue.int("x"), 0)
        XCTAssertTrue(ResourceValue.bool("YES", previous: false))
        XCTAssertFalse(ResourceValue.bool("Off", previous: true))
        XCTAssertTrue(ResourceValue.bool("maybe", previous: true))   // остава предишното
        XCTAssertNil(ResourceValue.string(""))
    }
}
