public enum ActionError: Error, Equatable, Sendable, CustomStringConvertible {
    case noSuchAction(String)
    /// The action exists, but not for these arguments.
    case notForArguments(String)
    case tooManyMaps(String)
    case remoteHost(action: String, host: String)
    case cannotExecute(String)
    case terminalMissing(String)
    case temporaryFile(String)
    case message(String)

    public var description: String {
        switch self {
        case .noSuchAction(let name): "There is no action named \"\(name)\"."
        case .notForArguments(let name): "The action \"\(name)\" cannot be used with these arguments."
        case .tooManyMaps(let name):
            "The action \"\(name)\" leads to more than \(DesktopDatabase.maximumMaps) other actions. Check it for a loop in MAP_ACTION."
        case .remoteHost(let name, let host):
            "The action \"\(name)\" cannot be executed on host \"\(host)\".\nExecuting actions on a remote host is not supported."
        case .cannotExecute(let command): "\"\(command)\" cannot be executed. Check that it is installed and that you may run it."
        case .terminalMissing(let name): "The terminal emulator \"\(name)\" was not found."
        case .temporaryFile(let reason): "A temporary file could not be created: \(reason)"
        case .message(let text): text
        }
    }
}
