import DtCalcCore
import XCTest

final class OptionTests: XCTestCase {
    func testCommandLine() {
        let options = CalcOptions(["-a", "4", "-m", "LOGICAL", "-b", "hex", "-notation", "SCI", "-trig", "GRAD", "-no_menu_bar", "-session", "dt1"])
        XCTAssertEqual(options.settings.accuracy, 4)
        XCTAssertEqual(options.settings.mode, .logical)
        XCTAssertEqual(options.settings.base, .hexadecimal)
        XCTAssertEqual(options.settings.notation, .scientific)
        XCTAssertEqual(options.settings.angle, .gradients)
        XCTAssertFalse(options.hasMenuBar)
        XCTAssertEqual(options.session, "dt1")
        XCTAssertTrue(options.warnings.isEmpty)
        XCTAssertEqual(CalcOptions(["-a", "12"]).warnings.count, 1)
        XCTAssertTrue(CalcOptions(["-x"]).showsHelp)
    }

    func testResourcesYieldToOptions() {
        var options = CalcOptions(["-b", "oct"])
        let resources = ["base": "hexadecimal", "mode": "financial", "trigType": "radians", "accuracy": "5", "display": "eng"]
        options.apply { resources[$0] }
        XCTAssertEqual(options.settings.base, .octal)
        XCTAssertEqual(options.settings.mode, .financial)
        XCTAssertEqual(options.settings.angle, .radians)
        XCTAssertEqual(options.settings.accuracy, 5)
        XCTAssertEqual(options.settings.notation, .engineering)
    }

    func testSessionKeepsEveryDigit() {
        var engine = CalcEngine()
        for key in "1/3=S4" { engine.press(key) }
        let text = CalcSession.text(engine, extra: ["x": "10"])
        XCTAssertTrue(text.contains("dtcalc*register4: 0.3333333333"))
        XCTAssertTrue(text.contains("dtcalc*x: 10"))
        var values: [String: String] = [:]
        for line in text.split(separator: "\n") {
            let parts = line.dropFirst("dtcalc*".count).split(separator: ":", maxSplits: 1)
            values[String(parts[0])] = parts[1].trimmingCharacters(in: .whitespaces)
        }
        var restored = CalcEngine()
        CalcSession.restore(&restored) { values[$0] }
        XCTAssertEqual(restored.memory[4], engine.memory[4])
        XCTAssertEqual(restored.value, engine.value)
        XCTAssertEqual(restored.financial[5], 12)
    }
}
