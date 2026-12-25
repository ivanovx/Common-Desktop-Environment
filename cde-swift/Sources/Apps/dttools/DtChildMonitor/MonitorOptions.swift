// The arguments of dtexec.

/// `-open`: what happens to the terminal after the command.
public enum Lingering: Equatable, Sendable {
    case forever
    case none
    /// Stays when the command ended within this many seconds.
    case ifShorter(Int)

    init(_ seconds: Int) { self = seconds < 0 ? .forever : seconds == 0 ? .none : .ifShorter(seconds) }
}

/// `-ttprocid procid_invocation_child`: the program that runs the action.
public struct Caller: Equatable, Sendable {
    public var procid: String
    public var invocation: Int32
    public var child: Int32

    init?(_ text: String) {
        let parts = text.split(separator: "_", omittingEmptySubsequences: false)
        guard parts.count >= 3, let invocation = Int32(parts[parts.count - 2]), let child = Int32(parts[parts.count - 1]),
              invocation != 0, child != 0 else { return nil }
        procid = parts.dropLast(2).joined(separator: "_")
        self.invocation = invocation
        self.child = child
    }
}

public struct MonitorOptions: Equatable, Sendable {
    public var lingering = Lingering.forever
    public var caller: Caller?
    public var temporaryFiles: [String] = []
    public var command: [String] = []

    /// Nil when the usage is wanted or needed.
    public init?(_ arguments: [String]) {
        var rest = arguments[...]
        while let argument = rest.first {
            if argument.hasPrefix("-h") { return nil }
            guard ["-open", "-ttprocid", "-tmp"].contains(argument) else { break }
            guard rest.count >= 2 else { return nil }
            let value = rest[rest.startIndex + 1]
            rest = rest.dropFirst(2)
            switch argument {
            case "-open": lingering = Lingering(Int(value) ?? 0)
            case "-ttprocid": caller = Caller(value)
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
        \t-ttprocid procid
        \t-tmp tmpfile [-tmp tmpfile ...]


        """
    }
}
