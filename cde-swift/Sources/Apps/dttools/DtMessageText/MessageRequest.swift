/// `[-s setno] catname msgno ['default' arg …]`; -s can also come second.
public struct MessageRequest: Equatable {
    public var set: Int32 = 1
    public var catalog = ""
    public var message: Int32 = 0
    public var text = ""
    public var arguments: [String] = []

    public init?(_ arguments: [String]) {
        var rest = arguments[...]
        func option(_ request: inout MessageRequest) -> Bool {
            guard rest.first == "-s" else { return true }
            guard rest.count >= 2, let number = Int32(rest[rest.startIndex + 1]) else { return false }
            request.set = number
            rest = rest.dropFirst(2)
            return true
        }
        guard option(&self), let name = rest.popFirst(), option(&self),
              let number = rest.popFirst().flatMap({ Int32($0) }) else { return nil }
        catalog = name
        message = number
        text = rest.popFirst() ?? ""
        self.arguments = Array(rest)
    }
}
