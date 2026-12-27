public struct PAMMessage: Equatable, Sendable {
    /// Суровото число: модулите на Linux-PAM имат и стилове извън четирите основни.
    public let style: Int32
    public let text: String
    public init(style: PAMMessageStyle, text: String) { self.init(style: style.rawValue, text: text) }
    public init(style: Int32, text: String) { self.style = style; self.text = text }
}
