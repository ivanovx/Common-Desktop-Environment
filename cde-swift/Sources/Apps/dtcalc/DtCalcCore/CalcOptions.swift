import Foundation

/// The command line of dtcalc (`get_options`), and the words of its
/// resources (`read_resources`).
public struct CalcOptions: Equatable, Sendable {
    public var display: String?
    public var settings = CalcEngine.Settings()
    /// Which settings the command line gave; resources do not change those.
    public private(set) var given: Set<String> = []
    public var hasMenuBar = true
    public var session: String?
    public var showsHelp = false
    public private(set) var warnings: [String] = []

    public init() {}

    public init(_ arguments: [String]) {
        var rest = arguments[...]
        func value(_ name: String) -> String? {
            guard let value = rest.popFirst() else {
                warnings.append("dtcalc: missing value of \(name)")
                return nil
            }
            return value
        }
        while let argument = rest.popFirst() {
            switch argument {
            case "-display": display = value(argument)
            case "-a":
                guard let text = value(argument) else { break }
                if let accuracy = Int(text), (0...9).contains(accuracy) { settings.accuracy = accuracy } else {
                    warnings.append("dtcalc: accuracy should be in the range 0-9")
                }
                given.insert("accuracy")
            case "-m": set("mode", value(argument), Self.mode) { $0.mode = $1 }
            case "-b": set("base", value(argument), Self.base) { $0.base = $1 }
            case "-notation": set("display", value(argument), Self.notation) { $0.notation = $1 }
            case "-trig": set("trigType", value(argument), Self.angle) { $0.angle = $1 }
            case "-no_menu_bar": hasMenuBar = false
            case "-session": session = value(argument)
            case "-D": break
            case "-?", "-v", "-help", "--help": showsHelp = true
            default:
                // X toolkit options with their values.
                if ["-geometry", "-xrm", "-name", "-title", "-fn", "-font", "-bg", "-fg"].contains(argument) { _ = rest.popFirst() }
                else if argument.hasPrefix("-") || argument.hasPrefix("+") { showsHelp = true }
            }
        }
    }

    private mutating func set<Value>(_ name: String, _ text: String?, _ read: (String) -> Value?, _ apply: (inout CalcEngine.Settings, Value) -> Void) {
        guard let text else { return }
        guard let value = read(text) else { return warnings.append("dtcalc: unknown \(name) \(text)") }
        apply(&settings, value)
        given.insert(name)
    }

    /// The words that options, resources and session files use, in any case.
    public static func mode(_ text: String) -> CalcMode? {
        CalcMode.allCases.first { $0.name.hasPrefix(text.lowercased()) && text.count >= 3 }
    }
    public static func base(_ text: String) -> NumberBase? {
        NumberBase.allCases.first { $0.name.hasPrefix(text.lowercased().prefix(3)) && text.count >= 3 }
    }
    public static func notation(_ text: String) -> Notation? {
        let text = text.lowercased()
        return text == "sci" ? .scientific : Notation.allCases.first { $0.name.hasPrefix(text.prefix(3)) && text.count >= 3 }
    }
    public static func angle(_ text: String) -> AngleUnit? {
        let text = text.lowercased()
        return text.hasPrefix("grad") ? .gradients : text.hasPrefix("deg") ? .degrees : text.hasPrefix("rad") ? .radians : nil
    }

    /// Resources apply what the command line did not say.
    public mutating func apply(resource: (String) -> String?) {
        func take<Value>(_ name: String, _ read: (String) -> Value?, _ apply: (inout CalcEngine.Settings, Value) -> Void) {
            guard !given.contains(name), let text = resource(name) else { return }
            guard let value = read(text.trimmingCharacters(in: .whitespaces)) else { return warnings.append("dtcalc: unknown \(name) \(text)") }
            apply(&settings, value)
        }
        take("accuracy", { Int($0).flatMap { (0...9).contains($0) ? $0 : nil } }) { $0.accuracy = $1 }
        take("base", Self.base) { $0.base = $1 }
        take("display", Self.notation) { $0.notation = $1 }
        take("mode", Self.mode) { $0.mode = $1 }
        take("trigType", Self.angle) { $0.angle = $1 }
    }

    public static func usage(_ program: String) -> String {
        """
        Usage: \(program) [-a accuracy] [-m mode] [-b base] [-notation display_mode]
        \t[-trig trigonometric_type] [-no_menu_bar] [-session session_file] [-?]
        \tmode: FINANCIAL, LOGICAL, SCIENTIFIC
        \tbase: BIN, OCT, DEC, HEX
        \tdisplay_mode: FIX, ENG, SCI
        \ttrigonometric_type: DEG, RAD, GRAD

        """
    }
}

/// The state that a session keeps, as resource lines (`SaveSession`).
public enum CalcSession {
    public static func text(_ engine: CalcEngine, extra: [String: String]) -> String {
        var lines = [
            "accuracy: \(engine.settings.accuracy)", "base: \(engine.settings.base.name)", "display: \(engine.settings.notation.name)",
            "mode: \(engine.settings.mode.name)", "trigType: \(engine.settings.angle.name)", "displayed: \(CalcFormat.exact(engine.value))",
        ]
        lines += engine.memory.enumerated().map { "register\($0.offset): \(CalcFormat.exact($0.element))" }
        lines += engine.financial.enumerated().map { "fregister\($0.offset): \(BigNumber($0.element).map(CalcFormat.exact) ?? "0")" }
        lines += extra.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }
        return lines.map { "dtcalc*" + $0 }.joined(separator: "\n") + "\n"
    }

    /// The numbers of a session: displayed, register0-9 and fregister0-5.
    /// Old files of the C dtcalc have them in the base of the session.
    public static func restore(_ engine: inout CalcEngine, resource: (String) -> String?) {
        func number(_ name: String) -> BigNumber? {
            resource(name).flatMap { CalcFormat.parse($0, base: .decimal) ?? CalcFormat.parse($0, base: engine.settings.base) }
        }
        var memory: [Int: BigNumber] = [:], financial: [Int: Double] = [:]
        for index in 0..<10 { memory[index] = number("register\(index)") }
        for index in 0..<6 { financial[index] = number("fregister\(index)")?.double }
        engine.restore(memory: memory, financial: financial)
        if let shown = number("displayed") { engine.enter(shown) }
    }
}
