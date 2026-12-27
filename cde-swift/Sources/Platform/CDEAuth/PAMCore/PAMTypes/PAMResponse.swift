public struct PAMResponse: Equatable, Sendable {
    public let text: String?
    public init(text: String? = nil) { self.text = text }
}
