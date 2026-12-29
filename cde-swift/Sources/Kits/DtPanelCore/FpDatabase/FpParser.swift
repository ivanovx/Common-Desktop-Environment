/// Turns the logical lines of one file into records.
struct FpParser {
    private enum State {
        case outside
        /// A record was named, its `{` comes next.
        case named(FpRecord)
        case inside
    }

    private let reader: FpReader
    private let source: String
    private var state = State.outside
    /// The record being filled while the state is `inside`.
    private var record = FpRecord(kind: "", name: "", fields: [], source: "", line: 0)
    private var variables: [String: String] = [:]
    private(set) var records: [FpRecord] = []
    private(set) var diagnostics: [FpDiagnostic] = []

    init(reader: FpReader, source: String) {
        self.reader = reader
        self.source = source
    }

    mutating func parse(_ line: FpLogicalLines.Bytes, number: Int) {
        guard let first = line.first, first != UInt8(ascii: "#") else { return }
        switch state {
        case .outside:
            if !define(line, number: number) { begin(line, number: number) }
        case .named(let named):
            if line.elementsEqual("{".utf8) {
                record = named
                state = .inside
            } else {
                report("Expected '{' after \(named.kind) \(named.name)", number)
                state = .outside
                begin(line, number: number, reportsErrors: false)
            }
        case .inside:
            if line.elementsEqual("}".utf8) {
                records.append(record)
                state = .outside
            } else {
                let (keyword, value) = line.firstWordAndRest
                record.fields.append(FpField(keyword: keyword.string, value: expanded(value), line: number))
            }
        }
    }

    mutating func finish() {
        switch state {
        case .outside: break
        case .named(let open): report("Unfinished record \(open.kind) \(open.name)", open.line)
        case .inside: report("Unfinished record \(record.kind) \(record.name)", record.line)
        }
    }

    /// `set ИМЕ=стойност`, valid only outside a record; false for other lines.
    private mutating func define(_ line: FpLogicalLines.Bytes, number: Int) -> Bool {
        let (word, body) = line.firstWordAndRest
        guard word.elementsEqual("set".utf8), word.endIndex != line.endIndex else { return false }
        guard let equals = body.firstIndex(of: UInt8(ascii: "=")) else {
            report("Invalid set -- \(line.string)", number, .warning)
            return true
        }
        var name = body[..<equals], value = body[(equals + 1)...]
        name.trimEnd()
        value.trimStart()
        variables[name.string] = expanded(value)
        return true
    }

    /// `KIND name`, with the `{` on the same line or on the next one.
    private mutating func begin(_ line: FpLogicalLines.Bytes, number: Int, reportsErrors: Bool = true) {
        if line.elementsEqual("{".utf8) || line.elementsEqual("}".utf8) {
            if reportsErrors { report("Unexpected '\(line.string)' outside of a record", number) }
            return
        }
        var header = line
        let opens = header.last == UInt8(ascii: "{")
        if opens { header.removeLast() }
        var (kind, name) = header.firstWordAndRest
        name.trimEnd()
        guard !name.isEmpty else {
            if reportsErrors { report("Record without a name -- \(line.string)", number) }
            return
        }
        let named = FpRecord(kind: kind.string, name: expanded(name), fields: [], source: source, line: number)
        if opens {
            record = named
            state = .inside
        } else {
            state = .named(named)
        }
    }

    private func expanded(_ bytes: FpLogicalLines.Bytes) -> String {
        bytes.contains(UInt8(ascii: "$")) ? reader.expand(bytes.string, vars: variables) : bytes.string
    }

    private mutating func report(_ message: String, _ line: Int, _ severity: FpDiagnostic.Severity = .error) {
        diagnostics.append(.init(severity, message, source: source, line: line))
    }
}
