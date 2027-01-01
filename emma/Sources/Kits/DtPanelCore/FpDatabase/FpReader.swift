import Foundation

/// Четец на EDS текстовата база данни (формат на `.fp` и `.dt` файловете):
///
///     set DtDbVersion=1.0
///     # коментар
///     CONTROL Name
///     {
///         KEYWORD   стойност до края на реда
///     }
///
/// Поддържа `\` за продължаване на ред, `set ИМЕ=стойност` и `$ИМЕ` / `${ИМЕ}`.
public struct FpReader: Sendable {
    public var environment: [String: String]

    public init(environment: [String: String] = ProcessInfo.processInfo.environment) {
        self.environment = environment
    }

    public func parse(_ text: String, source: String,
                      diagnostics: inout [FpDiagnostic]) -> [FpRecord] {
        var text = text
        return text.withUTF8 { bytes in
            var parser = FpParser(reader: self, source: source)
            FpLogicalLines(bytes).forEach { parser.parse($1, number: $0) }
            parser.finish()
            diagnostics += parser.diagnostics
            return parser.records
        }
    }

    /// Разгъване на `$ИМЕ` и `${ИМЕ}` (първо `set` променливи, после средата).
    /// Непознати променливи остават непроменени.
    func expand(_ s: String, vars: [String: String]) -> String {
        guard s.contains("$") else { return s }
        var out = ""
        var idx = s.startIndex
        func lookup(_ name: String) -> String? { vars[name] ?? environment[name] }

        while idx < s.endIndex {
            let ch = s[idx]
            if ch == "$" {
                let next = s.index(after: idx)
                if next < s.endIndex, s[next] == "{" {
                    if let close = s[next...].firstIndex(of: "}") {
                        let name = String(s[s.index(after: next)..<close])
                        if let v = lookup(name) {
                            out += v
                            idx = s.index(after: close)
                            continue
                        }
                    }
                } else {
                    var k = next
                    while k < s.endIndex, s[k].isLetter || s[k].isNumber || s[k] == "_" {
                        k = s.index(after: k)
                    }
                    if k > next, let v = lookup(String(s[next..<k])) {
                        out += v
                        idx = k
                        continue
                    }
                }
            }
            out.append(ch)
            idx = s.index(after: idx)
        }
        return out
    }
}
