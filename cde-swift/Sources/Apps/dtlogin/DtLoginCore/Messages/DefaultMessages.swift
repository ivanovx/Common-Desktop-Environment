public struct DefaultMessages: MessageCatalog {
    public init() {}
    public func message(set: Int, number: Int, default defaultText: String) -> String {
        defaultText
    }
}
