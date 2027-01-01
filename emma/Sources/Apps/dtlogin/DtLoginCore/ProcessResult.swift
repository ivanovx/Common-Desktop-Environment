/// Статус от waitpid().
public struct ProcessResult: Equatable, CustomStringConvertible {
    public let status: Int32
    public init(status: Int32) { self.status = status }

    /// Сигналът, убил процеса, или nil.
    public var signal: Int32? { status & 0x7F == 0 ? nil : status & 0x7F }
    /// Кодът на изход, или nil при сигнал.
    public var exitCode: Int32? { signal == nil ? (status >> 8) & 0xFF : nil }

    public var description: String {
        signal.map { "killed by signal \($0)" } ?? "exit code \(exitCode ?? 0)"
    }
}
