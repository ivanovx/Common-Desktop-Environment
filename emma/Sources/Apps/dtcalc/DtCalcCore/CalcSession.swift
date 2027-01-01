import Foundation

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
