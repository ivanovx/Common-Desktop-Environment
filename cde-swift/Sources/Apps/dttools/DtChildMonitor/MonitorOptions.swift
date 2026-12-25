// The arguments of dtexec.

/// `-open`: what happens to the terminal after the command.
public enum Lingering: Equatable, Sendable {
    case forever
    case none
    /// Stays when the command ended within this many seconds.
    case ifShorter(Int)

    init(_ seconds: Int) { self = seconds < 0 ? .forever : seconds == 0 ? .none : .ifShorter(seconds) }
}

public struct MonitorOptions: Equatable, Sendable {
    public var lingering = Lingering.forever
    public var temporaryFiles: [String] = []
    public var command: [String] = []

    /// Nil when the usage is wanted or needed.
    public init?(_ arguments: [String]) {
        var rest = arguments[...]
        while let argument = rest.first {
            if argument.hasPrefix("-h") { return nil }
            guard ["-open", "-tmp"].contains(argument) else { break }
            guard rest.count >= 2 else { return nil }
            let value = rest[rest.startIndex + 1]
            rest = rest.dropFirst(2)
            switch argument {
            case "-open": lingering = Lingering(Int(value) ?? 0)
            default: temporaryFiles.append(value)
            }
        }
        command = Array(rest)
    }

    public static func usage(_ program: String) -> String {
        """
        Usage:
        \t\(program) [-options ...] cmd [cmd arg ...]

        where options include:
        \t-open open-option
        \t\t-1 (default) continue to execute after cmd terminates,
        \t\t   thus keeping the terminal window open.
        \t\t 0 exit as soon as cmd terminates, thus allowing
        \t\t   the terminal window to close.
        \t\t n continue to execute if cmd terminates within n
        \t\t   seconds of starting.
        \t-tmp tmpfile [-tmp tmpfile ...]


        """
    }
}
