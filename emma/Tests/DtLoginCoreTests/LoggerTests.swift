import XCTest
@testable import DtLoginCore
#if canImport(Glibc)
import Glibc
#endif

final class LoggerTests: XCTestCase {
    private var dir = ""

    override func setUp() {
        var template = Array("/tmp/dtlogin-log-XXXXXX".utf8CString)
        dir = template.withUnsafeMutableBufferPointer {
            String(cString: mkdtemp($0.baseAddress!)!)
        }
    }

    override func tearDown() {
        unlink("\(dir)/log")
        rmdir(dir)
    }

    private var logText: String {
        String(decoding: readFileBytes("\(dir)/log") ?? [], as: UTF8.self)
    }

    func testMessageFormat() {
        XCTAssertEqual(MessageFormat.format("Can not open errorLogFile %1$s\n", ["/x"]),
                       "Can not open errorLogFile /x\n")
        XCTAssertEqual(MessageFormat.format("%s and %5.2s, %ld%%", ["a", "b", "7"]), "a and b, 7%")
        XCTAssertEqual(MessageFormat.format("%2$s %1$s", ["x", "y"]), "y x")
        XCTAssertEqual(MessageFormat.format("%s", []), "")
    }

    func testErrorAndInfoAreAppended() {
        let log = Logger(config: LogConfig(errorLogFile: "\(dir)/log"))
        log.error("boom\n")
        log.info("hello\n")
        let text = logText
        XCTAssertTrue(text.contains("error (pid \(getpid())): boom\n"))
        XCTAssertTrue(text.contains("info (pid \(getpid())): hello\n"))
        XCTAssertLessThan(text.range(of: "boom")!.lowerBound, text.range(of: "hello")!.lowerBound)
    }

    func testDebugPrefixAndLevel() {
        let log = Logger()
        var captured = ""
        log.writeStdout = { captured += $0 }
        log.displayName = ":0"

        log.debug("ignored\n")
        XCTAssertEqual(captured, "")

        log.config.debugLevel = 1
        log.debug("a")
        log.debug("b\n")
        log.debug("c\n")
        XCTAssertEqual(captured, "(:0) ab\n(:0) c\n")
    }

    func testTrimKeepsNewestWholeLines() {
        func line(_ i: Int) -> String {
            "line" + (i < 10 ? "0\(i)" : "\(i)") + String(repeating: "x", count: 93) + "\n"
        }
        let content = (0..<30).map(line).joined() // 3000 байта
        let fd = open("\(dir)/log", O_WRONLY | O_CREAT | O_TRUNC, 0o644)
        writeAll(fd: fd, content)
        close(fd)

        let log = Logger(config: LogConfig(errorLogFile: "\(dir)/log", errorLogSize: 1)) // 1 КБ
        log.trimErrorFile()

        let bytes = readFileBytes("\(dir)/log") ?? []
        XCTAssertEqual(bytes.count, 700)
        XCTAssertTrue(logText.hasPrefix("line23"))
        XCTAssertTrue(logText.hasSuffix(line(29)))
    }

    func testNoLogFileFallsBackToStderr() {
        // не трябва да се счупи без файл
        let log = Logger()
        log.info("to stderr\n")
    }

    func testCheckErrorFileDoesNotTruncate() {
        let fd = open("\(dir)/log", O_WRONLY | O_CREAT | O_TRUNC, 0o644)
        writeAll(fd: fd, "keep me\n")
        close(fd)
        Logger(config: LogConfig(errorLogFile: "\(dir)/log")).checkErrorFile()
        XCTAssertEqual(logText, "keep me\n")
    }
}
