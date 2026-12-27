import DtSvcCore

public struct SearchPathOptions: Equatable {
    public var isVerbose = false
    /// `-u`: shows the paths of this user.
    public var user: String?
    /// `-T`: goes through the mount point without asking ToolTalk.
    public var avoidsToolTalk = false
    /// `-o`: takes directories that do not exist too.
    public var keepsMissing = false
    /// `-a`: cuts the mount point of the automounter.
    public var cutsAutomounter = false
    public var isCShell = false

    public static let usage = "Usage: dtsearchpath [ -v | -T | -o | -a | -csh | -ksh ] [ -u <login-name> ]"

    /// Nil when there is something wrong with the arguments.
    public init?(_ arguments: [String], shell: String?) {
        isCShell = shell?.contains("csh") ?? false
        var rest = arguments[...], isKornShell = false
        while let argument = rest.popFirst() {
            switch argument {
            case "-v": isVerbose = true
            case "-T": avoidsToolTalk = true
            case "-o": keepsMissing = true
            case "-a": cutsAutomounter = true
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
