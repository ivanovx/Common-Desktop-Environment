import DtCalcCore
import XCTest

final class EngineTests: XCTestCase {
    private func press(_ keys: String, mode: CalcMode = .scientific, _ change: (inout CalcEngine) -> Void = { _ in }) -> CalcEngine {
        var engine = CalcEngine()
        engine.set { $0.mode = mode }
        change(&engine)
        for key in keys { engine.press(key) }
        return engine
    }
    private func shown(_ keys: String, mode: CalcMode = .scientific) -> String { press(keys, mode: mode).display }

    func testLeftToRight() {
        XCTAssertEqual(shown("2+3*4="), "20.00")
        XCTAssertEqual(shown("2+3=="), "5.00")
        XCTAssertEqual(shown("2+3=+1="), "6.00")
        XCTAssertEqual(shown("2+3=7+1="), "8.00")
        XCTAssertEqual(shown("200%10="), "20.00")
        XCTAssertEqual(shown("2y10="), "1024.00")
        XCTAssertEqual(shown("2+9s="), "5.00")
    }

    func testTyping() {
        XCTAssertEqual(shown("12.5.5"), "12.55")
        XCTAssertTrue(press("12.5.").wantsBell)
        XCTAssertEqual(shown("12\u{8}"), "1")
        XCTAssertEqual(shown("1\u{8}"), "0.00")
        XCTAssertEqual(shown("2+3\u{8}4="), "6.00")
        XCTAssertEqual(shown("5C+1="), "-4.00")
        XCTAssertEqual(shown("5C2="), "-52.00")
        XCTAssertEqual(shown("2E3"), "2. +3")
        XCTAssertEqual(shown("2E3="), "2000.00")
        XCTAssertEqual(press("2E3C=").value, BigNumber(digits: "0.002"))
        XCTAssertEqual(shown("2E3\u{8}\u{8}"), "2.")
        XCTAssertTrue(press("a").wantsBell)
    }

    func testBasesAndSettings() {
        XCTAssertEqual(shown("255Bh"), "FF.00")
        XCTAssertEqual(shown("Bhff=Bd"), "255.00")
        XCTAssertEqual(shown("1.5A0"), "2")
        XCTAssertEqual(shown("12345=Ds"), "1.23e+4")
    }

    func testParentheses() {
        XCTAssertEqual(shown("2+(3*4"), "2.00+(3x4")
        XCTAssertEqual(shown("2+(3*4)"), "14.00")
        XCTAssertEqual(shown("(2+(3*4))*2="), "28.00")
        XCTAssertEqual(shown("5(2)"), "10.00")
        XCTAssertEqual(shown("(1+2)(3"), "3.00X(3")
        XCTAssertEqual(shown("2+(3*4="), "14.00")
        XCTAssertEqual(shown("2+(\u{8}3="), "5.00")
        XCTAssertEqual(shown("2+(3*5\u{8}4)"), "14.00")
        XCTAssertEqual(shown("(9s+1)"), "4.00")
        XCTAssertTrue(press("(1/0)").isError)
    }

    func testErrorsWaitForClear() {
        let engine = press("1/0=5")
        XCTAssertEqual(engine.display, "Error")
        XCTAssertEqual(engine.operatorText, "CLR")
        XCTAssertEqual(shown("1/0=\u{7f}5"), "5")
        XCTAssertEqual(press("2i\u{3}").display, "acos DOMAIN error")
    }

    func testTrigonometry() {
        XCTAssertEqual(shown("30\u{13}"), "0.50")
        XCTAssertEqual(shown("2+30\u{13}="), "2.50")
        XCTAssertEqual(shown("1i\u{14}"), "45.00")
        XCTAssertEqual(shown("1i\u{14}Tg"), "50.00")
        XCTAssertEqual(shown("Tr0\u{3}"), "1.00")
        XCTAssertTrue(press("90\u{14}").isError)
        XCTAssertEqual(shown("1h\u{13}"), "1.18")
    }

    func testMemory() {
        XCTAssertEqual(shown("5S1 7S+1R1".replacingOccurrences(of: " ", with: "")), "12.00")
        XCTAssertEqual(shown("5S1=9X1"), "5.00")
        XCTAssertEqual(shown("#4"), "2.54")
        XCTAssertTrue(press("Rz").wantsBell)
    }

    func testFunctionsOfTheUser() {
        let twice: (inout CalcEngine) -> Void = { $0.functions[1] = .init("*2=", "twice") }
        XCTAssertEqual(press("21F1", twice).display, "42.00")
        let wrong = press("21F2") { $0.functions[2] = .init("/0=", "") }
        XCTAssertEqual(wrong.display, "21")
        XCTAssertFalse(wrong.isError)
        XCTAssertFalse(press("F3") { $0.functions[3] = .init("F3", "") }.isError)
    }

    func testLogic() {
        XCTAssertEqual(shown("12&10=", mode: .logical), "8.00")
        XCTAssertEqual(shown("0~", mode: .logical), "4294967295.00")
        XCTAssertEqual(shown("1<4", mode: .logical), "16.00")
        XCTAssertEqual(shown("65537[", mode: .logical), "1.00")
        XCTAssertEqual(shown("5n5=", mode: .logical), "4294967295.00")
        XCTAssertEqual(shown("99999999999999999]", mode: .logical), "ERR:Num too large for operation")
    }

    /// A loan of 100000 for 30 years at 8 % costs 733.76 a month.
    func testFinance() {
        let loan = "360T8\u{12}100000p0v"
        XCTAssertEqual(press(loan + "P", mode: .financial).display, "-733.76")
        XCTAssertEqual(press("360T8\u{12}733.76CP0vp", mode: .financial).display, "99999.38")
        XCTAssertEqual(press("360T100000p733.76CP0v\u{12}", mode: .financial).display, "8.00")
        XCTAssertEqual(press("8\u{12}100000p733.76CP0vT", mode: .financial).value.double, 360, accuracy: 0.01)
        XCTAssertEqual(press("TP", mode: .financial).display, "ERROR: No Solution")
        XCTAssertNotNil(press("\u{14}", mode: .financial).notice)
        // cost 8000, salvage 900, life 6, period 4
        let asset = "8000S0900S16S24S3"
        XCTAssertEqual(shown(asset + "\u{13}", mode: .financial), "1183.33")
        XCTAssertEqual(shown(asset + "\u{19}", mode: .financial), "1014.29")
        XCTAssertEqual(shown(asset + "\u{4}", mode: .financial), "790.12")
    }

    func testDefinitionFile() {
        var engine = CalcEngine()
        CalcDefinitions.read("# c1 5\nc1 -2.5 minus\nF2 2\\sx three\nr3 7\nC9 nonsense\n", into: &engine)
        XCTAssertEqual(engine.constants[1], .init("-2.5", "minus"))
        XCTAssertEqual(engine.functions[2].value, "2\u{13}x")
        XCTAssertEqual(engine.memory[3], BigNumber(7))
        XCTAssertEqual(engine.constants[9].value, "0.0610")
        let text = CalcDefinitions.changed("c1 1 a\nF1 2\n", .constant, 1, .init("3", "b"))
        XCTAssertEqual(text, "#c1 1 a\nF1 2\nC1 3 b\n")
        XCTAssertEqual(CalcDefinitions.changed(text, .function, 1, .init("\u{13}", "")), "#c1 1 a\n#F1 2\nC1 3 b\nF1 \\s\n")
    }
}
