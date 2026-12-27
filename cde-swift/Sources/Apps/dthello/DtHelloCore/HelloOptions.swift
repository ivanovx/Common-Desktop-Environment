/// Options of dthello. What is nil comes from the resources (class Dthello).
public struct HelloOptions: Equatable, Sendable {
    public static let maximumFiles = 5, defaultTimeout = 240
    public static let defaultText = "Starting the\nCommon Desktop Environment\n\n"

    public var display: String?, background: String?, foreground: String?, font: String?, string: String?
    public var timeout: Int?
    public var files: [String] = []
    /// Messages for standard error.
    public private(set) var warnings: [String] = []

    /// Nil for an unknown option: the caller shows the usage.
    public init?(_ arguments: [String], program: String = "dthello") {
        var rest = arguments[...]
        while let option = rest.popFirst() {
            guard ["-display", "-bground", "-fground", "-font", "-fnt", "-string", "-timeout", "-file"].contains(option),
                  let value = rest.popFirst() else { return nil }
            switch option {
            case "-display": display = value
            case "-bground": background = value
            case "-fground": foreground = value
            case "-string": string = value
            case "-timeout":
                timeout = Int(value).flatMap { $0 > 0 ? $0 : nil }
                if timeout == nil {
                    warnings.append("\(program): timeout must be positive")
                    timeout = Self.defaultTimeout
                }
            case "-file":
                if files.count < Self.maximumFiles { files.append(value) } else {
                    warnings.append("\(program): Maximum of \(Self.maximumFiles) files allowed, skipping \(value)")
                }
            default: font = value
            }
        }
    }

    public static func usage(_ program: String) -> String {
        """
        usage: \(program) [-display <display>] [-bground <color>] [-fground <color>]
        \t[-font <font>] [-string <message>] [-timeout <seconds>] [-file <name>]

        """
    }
}
