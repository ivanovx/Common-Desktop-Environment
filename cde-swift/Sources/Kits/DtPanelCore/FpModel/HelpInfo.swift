public struct HelpInfo: Equatable, Sendable {
    public var string: String?
    public var volume: String?
    public var topic: String?
    public init(string: String? = nil, volume: String? = nil, topic: String? = nil) {
        self.string = string; self.volume = volume; self.topic = topic
    }
}
