public struct CommandPlan: Equatable, Sendable {
    public var arguments: [String]
    public var window: WindowType
    /// After the name of the terminal emulator, before `-e`.
    public var terminalOptions: [String]
    public var title: String
    public var directory: String
    /// EXEC_HOST, when it is given.
    public var hosts: [String]

    public init(arguments: [String], window: WindowType, terminalOptions: [String] = [], title: String,
                directory: String, hosts: [String] = []) {
        self.arguments = arguments
        self.window = window
        self.terminalOptions = terminalOptions
        self.title = title
        self.directory = directory
        self.hosts = hosts
    }
}
