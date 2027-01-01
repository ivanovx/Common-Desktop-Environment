import enum DtSvcCore.ShortCommand

enum SessionError: Error, CustomStringConvertible {
    case usage(String)
    case missingExecutable(String)

    var description: String {
        switch self {
        case .usage(let message): return message
        case .missingExecutable(let path): return "executable not found or not executable: \(path)"
        }
    }
}
