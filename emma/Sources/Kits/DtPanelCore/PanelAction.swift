/// An action by its name, and the files it gets.
public struct PanelAction: Equatable, Sendable {
    public var name: String
    public var arguments: [String]
    public init(name: String, arguments: [String] = []) {
        self.name = name; self.arguments = arguments
    }
}
