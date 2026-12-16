import XCTest
@testable import DtLoginCore
#if canImport(Glibc)
import Glibc
#endif

final class UtilTests: XCTestCase {
    func testEnvironmentGetSet() {
        var env = ProcessEnvironment(["PATH=/bin", "HOME=/root"])
        XCTAssertEqual(env.get("HOME"), "/root")
        XCTAssertNil(env.get("HOM"))
        env.set("HOME", "/home/bob")
        env.set("LANG", "C")
        XCTAssertEqual(env.entries, ["PATH=/bin", "HOME=/home/bob", "LANG=C"])
    }

    func testEmptyValueIsStoredWithEquals() {
        var env = ProcessEnvironment()
        env.set("EMPTY", "")
        env.set("EMPTY", "x")
        XCTAssertEqual(env.entries, ["EMPTY=x"])
    }

    func testParseEnv() {
        var env = ProcessEnvironment()
        env.parse("A=1  B=two=2\tnoequals =bad C=")
        XCTAssertEqual(env.entries, ["A=1", "B=two=2", "C="])
    }

    func testParseArgs() {
        XCTAssertEqual(ProcessEnvironment.parseArgs(["x"], "  a  b\tc "), ["x", "a", "b", "c"])
        XCTAssertEqual(ProcessEnvironment.parseArgs([], ""), [])
    }

    func testSetLang() {
        var env = ProcessEnvironment(["LANGLIST=C de_DE en_US"])
        var lang = "en_US"
        LanguageList.setLang(displayLanguage: &lang, env: &env)
        XCTAssertEqual(env.get("LANG"), "en_US")
        XCTAssertEqual(lang, "en_US")

        lang = "xx_XX"
        LanguageList.setLang(displayLanguage: &lang, env: &env)
        XCTAssertEqual(env.get("LANG"), "C")
        XCTAssertEqual(lang, "C")

        var empty = ProcessEnvironment()
        lang = "de_DE"
        LanguageList.setLang(displayLanguage: &lang, env: &empty)
        XCTAssertEqual(empty.get("LANG"), "C")
    }

    func testMakeLanguageList() {
        var template = Array("/tmp/dtlogin-test-XXXXXX".utf8CString)
        let dir = template.withUnsafeMutableBufferPointer {
            String(cString: mkdtemp($0.baseAddress!)!)
        }
        mkdir("\(dir)/en_US", 0o755)
        mkdir("\(dir)/de_DE", 0o755)
        mkdir("\(dir)/.hidden", 0o755)
        close(open("\(dir)/plainfile", O_CREAT | O_WRONLY, 0o644))
        defer {
            for d in ["en_US", "de_DE", ".hidden"] { rmdir("\(dir)/\(d)") }
            unlink("\(dir)/plainfile")
            rmdir(dir)
        }

        XCTAssertEqual(LanguageList.make(nlsDir: dir, timeout: 5), ["C", "de_DE", "en_US"])
        XCTAssertEqual(LanguageList.make(nlsDir: dir, timeout: 0), ["C", "de_DE", "en_US"])
        XCTAssertEqual(LanguageList.make(nlsDir: dir + "/missing", timeout: 5), ["C"])
    }

    func testDefaultMessages() {
        XCTAssertEqual(DefaultMessages().message(set: 1, number: 2, default: "hello"), "hello")
    }
}
