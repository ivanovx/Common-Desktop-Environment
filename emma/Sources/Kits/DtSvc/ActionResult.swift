import DtSvcCore

public struct ActionResult: Equatable, Sendable {
    /// Commands started and messages sent.
    public var started = 0
    public var errors: [ActionError] = []
    public var isCanceled = false
    /// Buffers that the action changed, by the place of the argument.
    public var buffers: [Int: [UInt8]] = [:]
    /// Of the last command that failed, else 0.
    public var exitStatus: Int32 = 0

    public init() {}
}
