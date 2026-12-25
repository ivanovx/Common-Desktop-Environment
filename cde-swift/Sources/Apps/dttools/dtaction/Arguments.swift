// The arguments of dtaction.

struct DtActionArguments: Equatable {
    var display: String?
    var user: String?
    var directory: String?
    var host: String?
    var terminalOptions: String?
    var action: String?
    var files: [String] = []

    /// Options of the C toolkit, which mean nothing here; each has a value.
    /// `-timeout` is from the first release and still in the .dt files.
    private static let ignoredWithValue: Set<String> = [
        "-timeout", "-geometry", "-bg", "-background", "-fg", "-foreground", "-bw", "-borderwidth", "-bd",
        "-bordercolor", "-fn", "-font", "-name", "-title", "-xrm", "-xnllanguage", "-selectionTimeout",
    ]
    private static let ignored: Set<String> = ["-iconic", "-rv", "-reverse", "+rv", "-synchronous", "+synchronous"]

    /// The options of dtaction itself can be anywhere, as in C. The
    /// others only before the action: after it they can be its arguments.
    init(_ arguments: [String]) {
        var rest = arguments[...]
        while let argument = rest.popFirst() {
            switch argument {
            case "-display" where !rest.isEmpty: display = rest.removeFirst()
            case "-user" where !rest.isEmpty: user = rest.removeFirst()
            case "-contextDir" where !rest.isEmpty: directory = rest.removeFirst()
            case "-execHost" where !rest.isEmpty: host = rest.removeFirst()
            case "-termOpts" where !rest.isEmpty: terminalOptions = rest.removeFirst()
            case _ where action == nil && Self.ignored.contains(argument): break
            case _ where action == nil && Self.ignoredWithValue.contains(argument): _ = rest.popFirst()
            case _ where action == nil: action = argument
            default: files.append(argument)
            }
        }
    }

    /// The same arguments for a dtaction that the other user runs.
    var withoutUser: [String] {
        var result: [String] = []
        for (name, value) in [("-display", display), ("-contextDir", directory), ("-execHost", host), ("-termOpts", terminalOptions)] {
            if let value { result += [name, value] }
        }
        return result + [action].compactMap { $0 } + files
    }
}
