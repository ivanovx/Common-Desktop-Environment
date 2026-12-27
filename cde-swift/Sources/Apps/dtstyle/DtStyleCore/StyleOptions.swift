public struct StyleOptions: Equatable, Sendable {
    public var display: String?
    /// Dialogs that are open at the start.
    public var open: [StyleComponent] = []
    public var showsHelp = false

    public struct Failure: Error, Equatable, Sendable { public var text: String }

    public static func usage(_ program: String) -> String {
        "Usage: \(program) [-display <display>] [-open <dialog>[,<dialog>…]]\nDialogs: "
            + StyleComponent.allCases.map(\.rawValue).joined(separator: " ") + "\n"
    }

    public init(_ arguments: [String]) throws {
        var rest = arguments[...]
        while let option = rest.popFirst() {
            func value() throws -> String {
                guard let value = rest.popFirst() else { throw Failure(text: "\(option) needs a value") }
                return value
            }
            switch option {
            case "-display": display = try value()
            case "-open":
                open = try value().split(separator: ",").map {
                    guard let component = StyleComponent(rawValue: $0.lowercased()) else { throw Failure(text: "unknown dialog \($0)") }
                    return component
                }
            // From sessions that the C program was saved in.
            case "-session": _ = try value()
            case "-help", "--help", "-h": showsHelp = true
            default: throw Failure(text: "unknown option \(option)")
            }
        }
    }

    /// The command that brings the open dialogs back (WM_COMMAND).
    public static func command(_ program: String, open: [StyleComponent]) -> [String] {
        [program] + (open.isEmpty ? [] : ["-open", open.map(\.rawValue).joined(separator: ",")])
    }
}
