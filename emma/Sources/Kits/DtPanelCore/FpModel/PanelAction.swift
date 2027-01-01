/// `PUSH_ACTION` / `DROP_ACTION`: име на действие + аргументи-файлове.
public struct PanelAction: Equatable, Sendable {
    public var name: String
    public var arguments: [String]
    public init(name: String, arguments: [String] = []) {
        self.name = name; self.arguments = arguments
    }
}
