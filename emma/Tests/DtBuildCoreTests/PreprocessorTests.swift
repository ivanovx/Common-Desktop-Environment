@testable import DtBuildCore
import XCTest

// Expected outputs were produced by NetBSD tradcpp 0.5.3 (util/tradcpp).
final class PreprocessorTests: XCTestCase {
    private func run(_ text: String, comments: Bool = false,
                     defines: [(String, String)] = []) -> (String, Preprocessor) {
        let cpp = Preprocessor()
        cpp.retainComments = comments
        cpp.defineBuiltins()
        for (n, v) in defines { cpp.define(n, v) }
        let out = cpp.process(Array(text.utf8), name: "t.src")
        return (String(decoding: out, as: UTF8.self), cpp)
    }

    func testMacrosAndArguments() {
        let (out, cpp) = run("""
        #define A 1
        #define B(x, y) [x|y] "x" 'y'
        #define C(x) B(x, x) A
        #define ONE(a) <a>
        #define SELF SELF + 1
        B(1,2) C( foo ) A B
        B
        (3,
         4) tail
        ONE() ONE(()) ONE((a,b)) SELF __LINE__ __FILE__

        """)
        XCTAssertEqual(out, """
        [1|2] "1" '2' [ foo |  foo ] " foo " '  foo ' 1 1 B [3|  4] "3" '  4' tail
        <> <()> <(a,b)> SELF + 1 10 "t.src"

        """)
        XCTAssertFalse(cpp.failed)
    }

    func testCommentsBlankLinesAndContinuation() {
        let src = "a /* c */ b /* multi\nline */ c\n\n\"s /* k */\" don\\'t\nx \\\ny\r\n"
        XCTAssertEqual(run(src).0, "a  b  c\n\"s /* k */\" don\\'t\nx y\n")
        XCTAssertEqual(run(src, comments: true).0,
                       "a /* c */ b /* multi\nline */ c\n\"s /* k */\" don\\'t\nx y\n")
    }

    func testConditionals() {
        let (out, _) = run("""
        #define A 1
        #if defined(A) && (A + 2 * 3 == 7) || !defined B
        yes1
        #elif 1
        no
        #endif
        #if defined A ? 0 : 1
        no
        #elif (5 % 3) << 2 == 8 && -1 < 0 && ~0 == -1 && 0x10 == 16 && 010 == 8
        yes2
        #endif
        #ifdef UNDEF
        #if garbage ((
        #else
        #endif
        #elif A
        yes3
        #endif
        #ifndef A /* c */
        #else /* x */
        yes4
        #endif

        """)
        XCTAssertEqual(out, "yes1\nyes2\nyes3\nyes4\n")
    }

    func testDefinesFromCommandLine() {
        let (out, cpp) = run("XCOMM top\nKORNSHELL\n#define KORNSHELL other\n#undef X\n",
                             defines: [("XCOMM", "#"), ("KORNSHELL", "/bin/ksh")])
        XCTAssertEqual(out, "# top\n/bin/ksh\n")
        XCTAssertEqual(cpp.messages.count, 1, "a non-identical redefinition only warns")
        XCTAssertFalse(cpp.failed)
    }

    func testErrors() {
        XCTAssertTrue(run("#bogus\n").1.failed)
        XCTAssertFalse(run("#\n# /* only a comment */\n").1.failed)
        XCTAssertTrue(run("#if 1 / 0\n#endif\n").1.failed)
        XCTAssertFalse(run("#if 1\nopen\n").1.failed, "a missing #endif only warns")
        XCTAssertTrue(run("#error stop\n").1.failed)
    }
}
