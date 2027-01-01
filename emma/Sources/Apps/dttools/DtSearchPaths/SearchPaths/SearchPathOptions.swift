import DtSvcCore

public struct SearchPathOptions: Equatable {
    public var isVerbose = false
    /// `-u`: shows the paths of this user.
    public var user: String?
    /// `-o`: takes directories that do not exist too.
    public var keepsMissing = false
    public var isCShell = false

    public static let usage = "Usage: dtsearchpath [ -v | -o | -csh | -ksh ] [ -u <login-name> ]"

    /// Nil when there is something wrong with the arguments.
    public init?(_ arguments: [String], shell: String?) {
        isCShell = shell?.contains("csh") ?? false
        var rest = arguments[...], isKornShell = false
        while let argument = rest.popFirst() {
            switch argument {
            case "-v": isVerbose = true
            case "-T", "-a": break // of old scripts: about ToolTalk and its paths
            case "-o": keepsMissing = true
            case "-csh", "-c": isCShell = true
            case "-ksh": isKornShell = true
            case "-u":
                guard let name = rest.popFirst(), !name.hasPrefix("-") else { return nil }
                user = name
            default: return nil
            }
        }
        if isKornShell { isCShell = false }
    }
}
