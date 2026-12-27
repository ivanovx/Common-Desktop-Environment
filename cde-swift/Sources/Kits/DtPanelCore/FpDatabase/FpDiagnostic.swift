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
