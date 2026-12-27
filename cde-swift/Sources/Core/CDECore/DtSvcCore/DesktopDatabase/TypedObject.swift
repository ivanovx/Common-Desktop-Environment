/// An argument whose type is known.
public struct TypedObject: Equatable, Sendable {
    public var object: ActionObject
    /// As it was given.
    public var name: String
    /// Absolute. Empty for a buffer until it has a file.
    public var path: String
    public var type: String
    public var isWritable: Bool
    /// The user typed it in a prompt that asked for a string, so it can
    /// hold several words.
    public var isRawText = false

    public var objectClass: String { if case .buffer = object { "BUFFER" } else { "FILE" } }
}
