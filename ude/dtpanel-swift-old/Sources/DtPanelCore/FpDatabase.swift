import Foundation

// MARK: - Диагностика

public struct FpDiagnostic: Sendable, CustomStringConvertible, Equatable {
    public enum Severity: String, Sendable { case warning, error }
    public var severity: Severity
    public var message: String
    public var source: String
    public var line: Int

    public init(_ severity: Severity, _ message: String, source: String = "", line: Int = 0) {
        self.severity = severity
        self.message = message
        self.source = source
        self.line = line
    }

    public var description: String {
        let loc = source.isEmpty ? "" : "\(source):\(line): "
        return "\(loc)\(severity.rawValue): \(message)"
    }
}

// MARK: - Сурови записи

public struct FpField: Equatable, Sendable {
    public var keyword: String
    public var value: String
    public var line: Int
}

/// Един запис от `.fp`/`.dt` файл, напр. `CONTROL Clock { TYPE clock ... }`.
public struct FpRecord: Equatable, Sendable {
    public var kind: String
    public var name: String
    public var fields: [FpField]
    public var source: String
    public var line: Int

    /// Последната стойност на ключова дума (при повторение печели последната).
    public func value(_ keyword: String) -> String? {
        fields.last(where: { $0.keyword == keyword })?.value
    }

    public func values(_ keyword: String) -> [String] {
        fields.filter { $0.keyword == keyword }.map(\.value)
    }
}

// MARK: - Четец (еквивалент на _DtDbRead)

/// Четец на CDE текстовата база данни (формат на `.fp` и `.dt` файловете):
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

    private enum State {
        case top
        case awaitBrace(kind: String, name: String, line: Int)
        case inRecord(kind: String, name: String, line: Int, fields: [FpField])
    }

    public func parse(_ text: String, source: String,
                      diagnostics: inout [FpDiagnostic]) -> [FpRecord] {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
                             .replacingOccurrences(of: "\r", with: "\n")
        let physical = normalized.components(separatedBy: "\n")

        // 1. Логически редове (продължаване с обратна наклонена черта).
        var logical: [(line: Int, text: String)] = []
        var pending = ""
        var pendingStart = 0
        for (idx, raw) in physical.enumerated() {
            let lineNo = idx + 1
            var piece = raw
            // водещите интервали на продължаващ ред се свиват (остава интервалът преди `\`)
            if !pending.isEmpty {
                while piece.first == " " || piece.first == "\t" { piece.removeFirst() }
            }
            while piece.last == " " || piece.last == "\t" { piece.removeLast() }
            if piece.hasSuffix("\\") {
                if pending.isEmpty { pendingStart = lineNo }
                piece.removeLast()
                pending += piece
                continue
            }
            if !pending.isEmpty {
                logical.append((pendingStart, pending + piece))
                pending = ""
            } else {
                logical.append((lineNo, piece))
            }
        }
        if !pending.isEmpty { logical.append((pendingStart, pending)) }

        // 2. Автомат.
        var vars: [String: String] = [:]
        var records: [FpRecord] = []
        var state = State.top

        func header(_ line: String) -> (kind: String, name: String, brace: Bool)? {
            var rest = Substring(line)
            var brace = false
            if rest.hasSuffix("{") {
                brace = true
                rest = rest.dropLast()
            }
            let parts = rest.split(maxSplits: 1, omittingEmptySubsequences: true,
                                   whereSeparator: { $0 == " " || $0 == "\t" })
            guard parts.count == 2 else { return nil }
            let name = parts[1].trimmingCharacters(in: .whitespaces)
            return (String(parts[0]), name, brace)
        }

        for (lineNo, rawLine) in logical {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }

            // `set ИМЕ=стойност` е валидно само извън запис
            if case .top = state, line.hasPrefix("set"),
               line.dropFirst(3).first.map({ $0 == " " || $0 == "\t" }) == true {
                let body = line.dropFirst(3).trimmingCharacters(in: .whitespaces)
                if let eq = body.firstIndex(of: "=") {
                    let k = String(body[..<eq]).trimmingCharacters(in: .whitespaces)
                    let v = String(body[body.index(after: eq)...]).trimmingCharacters(in: .whitespaces)
                    vars[k] = expand(v, vars: vars)
                } else {
                    diagnostics.append(.init(.warning, "Невалиден set -- \(line)", source: source, line: lineNo))
                }
                continue
            }

            switch state {
            case .top:
                if line == "{" || line == "}" {
                    diagnostics.append(.init(.error, "Неочаквана '\(line)' извън запис", source: source, line: lineNo))
                    continue
                }
                guard let h = header(line) else {
                    diagnostics.append(.init(.error, "Запис без име -- \(line)", source: source, line: lineNo))
                    continue
                }
                state = h.brace
                    ? .inRecord(kind: h.kind, name: expand(h.name, vars: vars), line: lineNo, fields: [])
                    : .awaitBrace(kind: h.kind, name: expand(h.name, vars: vars), line: lineNo)

            case let .awaitBrace(kind, name, hline):
                if line == "{" {
                    state = .inRecord(kind: kind, name: name, line: hline, fields: [])
                } else {
                    diagnostics.append(.init(.error, "Очаквана '{' след \(kind) \(name)", source: source, line: lineNo))
                    state = .top
                    // повторно обработване на реда като заглавие
                    if let h = header(line) {
                        state = h.brace
                            ? .inRecord(kind: h.kind, name: expand(h.name, vars: vars), line: lineNo, fields: [])
                            : .awaitBrace(kind: h.kind, name: expand(h.name, vars: vars), line: lineNo)
                    }
                }

            case let .inRecord(kind, name, hline, fields):
                if line == "}" {
                    records.append(FpRecord(kind: kind, name: name, fields: fields,
                                            source: source, line: hline))
                    state = .top
                    continue
                }
                let parts = line.split(maxSplits: 1, omittingEmptySubsequences: true,
                                       whereSeparator: { $0 == " " || $0 == "\t" })
                let key = String(parts[0])
                let value = parts.count > 1
                    ? expand(parts[1].trimmingCharacters(in: .whitespaces), vars: vars) : ""
                var f = fields
                f.append(FpField(keyword: key, value: value, line: lineNo))
                state = .inRecord(kind: kind, name: name, line: hline, fields: f)
            }
        }

        switch state {
        case .top: break
        case let .awaitBrace(kind, name, l), let .inRecord(kind, name, l, _):
            diagnostics.append(.init(.error, "Незавършен запис \(kind) \(name)", source: source, line: l))
        }
        return records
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
