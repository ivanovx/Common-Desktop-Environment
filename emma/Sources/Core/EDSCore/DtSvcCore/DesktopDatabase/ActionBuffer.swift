/// Data that is not in a file. The action sees it as a temporary one.
public struct ActionBuffer: Equatable, Sendable {
    public var contents: [UInt8]
    /// A data type, when it is known.
    public var type: String?
    public var name: String?
    /// The action may change it.
    public var isWritable: Bool

    public init(contents: [UInt8], type: String? = nil, name: String? = nil, isWritable: Bool = false) {
        self.contents = contents
        self.type = type
        self.name = name
        self.isWritable = isWritable
    }
}
