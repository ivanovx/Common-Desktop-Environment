public struct SyncReport: Equatable, Sendable {
    public var files = 0
    public var directories = 0
    public var deleted = 0
    public var skipped = 0
    public var errors: [String] = []
    public var ok: Bool { errors.isEmpty }
    public init() {}
}
