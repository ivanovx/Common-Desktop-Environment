// ACTION records and their checks (DtSvc ActionDb.c).

import Foundation

public enum ActionType: String, Sendable { case command = "COMMAND", map = "MAP", message = "TT_MSG" }

/// What a COMMAND runs in.
public enum WindowType: String, Sendable {
    case noStdio = "NO_STDIO"
    case terminal = "TERMINAL"
    /// The terminal stays after the command ends. The default.
    case permanentTerminal = "PERM_TERMINAL"
}

/// `ARG_COUNT`: `*`, `n`, `<n` or `>n`.
public enum ArgumentCount: Equatable, Sendable {
    case any, exactly(Int), fewer(Int), more(Int)

    init?(_ text: String) {
        if text == "*" { self = .any; return }
        let sign = text.first.flatMap { "<>".contains($0) ? $0 : nil }
        guard let n = Int(String(sign == nil ? text[...] : text.dropFirst()).trimmedBlanks), n >= 0 else { return nil }
        switch sign {
        case "<": self = .fewer(n)
        case ">": self = .more(n)
        default: self = .exactly(n)
        }
    }

    func accepts(_ count: Int) -> Bool {
        switch self {
        case .any: true
        case .exactly(let n): count == n
        case .fewer(let n): count < n
        case .more(let n): count > n
        }
    }

    var specificity: Int {
        switch self {
        case .exactly: 4
        case .fewer: 3
        case .more: 2
        case .any: 1
        }
    }
}

public enum ArgumentMode: String, Sendable { case writable = "w", readOnly = "!w", any = "*" }

public enum MessageClass: String, Sendable { case request = "TT_REQUEST", notice = "TT_NOTICE" }
public enum MessageScope: String, Sendable {
    case session = "TT_SESSION", file = "TT_FILE", both = "TT_BOTH", fileInSession = "TT_FILE_IN_SESSION"
}
public enum MessageArgumentMode: String, Sendable { case input = "TT_IN", output = "TT_OUT", both = "TT_INOUT" }
public enum MessageValueType: String, Sendable {
    case undefined = "TT_REP_UNDEFINED", integer = "TT_REP_INTEGER", buffer = "TT_REP_BUFFER", string = "TT_REP_STRING"
}

/// `TT_ARGn_MODE`, `_VTYPE`, `_REP_TYPE` and `_VALUE`.
public struct MessageArgument: Equatable, Sendable {
    public var mode: MessageArgumentMode
    public var type: ActionTemplate
    public var representation: MessageValueType?
    public var value: ActionTemplate?
}

public struct Action: Equatable, Sendable {
    public struct Command: Equatable, Sendable {
        public var exec: ActionTemplate
        public var host: ActionTemplate?
        public var window = WindowType.permanentTerminal
        public var terminalOptions: ActionTemplate?
    }

    public struct Message: Equatable, Sendable {
        public var messageClass: MessageClass
        public var scope: MessageScope
        public var operation: ActionTemplate
        public var file: ActionTemplate?
        public var arguments: [MessageArgument]
    }

    public enum Body: Equatable, Sendable { case command(Command), map(String), message(Message) }

    public var name: String
    public var label: String?
    public var summary: String?
    public var icon: String?
    public var directory: String?
    public var body: Body
    /// Nil stands for `*`.
    public var classes: Set<String>?
    public var types: Set<String>?
    public var mode = ArgumentMode.any
    public var count = ArgumentCount.any
    public var file: String
    public var line: Int

    public var type: ActionType {
        switch body {
        case .command: .command
        case .map: .map
        case .message: .message
        }
    }

    public var displayLabel: String { label ?? name }

    /// Two actions with the same name that answer to the same arguments:
    /// the first one read is used.
    var signature: [String] {
        func list(_ set: Set<String>?) -> String { set?.sorted().joined(separator: ",") ?? "*" }
        return [name, list(classes), list(types), mode.rawValue, "\(count)"]
    }

    /// The more an action says about its arguments, the earlier it is tried.
    var weight: (Int, Int) {
        ((classes == nil ? 0 : 8) + (types == nil ? 0 : 4) + (mode == .any ? 0 : 2) + (count == .any ? 0 : 1),
         count.specificity)
    }

    /// The arguments that decide between actions with one name: the first
    /// object, and how many there are.
    public struct Arguments: Equatable, Sendable {
        public var objectClass: String?
        public var type: String?
        public var isWritable: Bool
        public var count: Int
        public init(objectClass: String? = nil, type: String? = nil, isWritable: Bool = true, count: Int = 0) {
            self.objectClass = objectClass
            self.type = type
            self.isWritable = isWritable
            self.count = count
        }
    }

    func accepts(_ arguments: Arguments) -> Bool {
        if let classes {
            guard let own = arguments.objectClass, classes.contains(own) else { return false }
        }
        if let types {
            guard let own = arguments.type, types.contains(own) else { return false }
        }
        guard count.accepts(arguments.count) else { return false }
        switch mode {
        case .any: return true
        case .writable: return arguments.isWritable
        case .readOnly: return !arguments.isWritable
        }
    }
}

struct ActionRecordError: Error { var message: String }

extension Action {
    private static let general: Set<String> = [
        "LABEL", "TYPE", "ARG_CLASS", "ARG_MODE", "ARG_TYPE", "ARG_COUNT", "DESCRIPTION", "ICON", "INSTANCE_ICON",
    ]
    private static let commandFields: Set<String> = ["EXEC_STRING", "EXEC_HOST", "CWD", "WINDOW_TYPE", "TERM_OPTS"]
    private static let mapFields: Set<String> = ["MAP_ACTION"]
    private static let messageFields: Set<String> = ["TT_CLASS", "TT_SCOPE", "TT_OPERATION", "TT_FILE"]

    /// `TT_ARG12_VALUE` is argument 12.
    private static func messageArgument(_ name: String) -> Int? {
        guard name.hasPrefix("TT_ARG") else { return nil }
        let rest = name.dropFirst(6), digits = rest.prefix { $0.isASCII && $0.isNumber }
        guard ["_MODE", "_VTYPE", "_REP_TYPE", "_VALUE"].contains(rest.dropFirst(digits.count)) else { return nil }
        return Int(digits)
    }

    /// Checks a record. Fields that make no sense are dropped with a
    /// warning; a record that cannot be used throws.
    init(_ record: DatabaseRecord, warn: (String) -> Void) throws {
        var fields: [String: String] = [:]
        for field in record.fields {
            let known = Self.general.contains(field.name) || Self.commandFields.contains(field.name)
                || Self.mapFields.contains(field.name) || Self.messageFields.contains(field.name)
                || Self.messageArgument(field.name) != nil
            guard known else { warn("unknown field \(field.name)"); continue }
            guard !field.value.isEmpty else { continue }
            guard fields[field.name] == nil else { throw ActionRecordError(message: "more than one \(field.name)") }
            fields[field.name] = field.value
        }

        func choice<T: RawRepresentable>(_ name: String, _: T.Type) -> T? where T.RawValue == String {
            guard let text = fields[name] else { return nil }
            if let value = T(rawValue: text) { return value }
            warn("invalid value \"\(text)\" of \(name)")
            return nil
        }
        func list(_ name: String) -> Set<String>? {
            guard let text = fields[name] else { return nil }
            let items = text.split(separator: ",").map { String($0).trimmedBlanks }.filter { !$0.isEmpty }
            return items.isEmpty || items.contains("*") ? nil : Set(items)
        }
        func template(_ name: String) -> ActionTemplate? { fields[name].map { ActionTemplate($0) } }
        func require(_ name: String) throws -> String {
            guard let value = fields[name] else { throw ActionRecordError(message: "\(name) is missing") }
            return value
        }
        func forbid(_ type: ActionType, _ names: Set<String>, messages: Bool) throws {
            for name in fields.keys.sorted() where names.contains(name)
                || (messages && (Self.messageFields.contains(name) || Self.messageArgument(name) != nil)) {
                throw ActionRecordError(message: "\(name) does not belong in an action of type \(type.rawValue)")
            }
        }

        let body: Body
        switch choice("TYPE", ActionType.self) ?? .command {
        case .command:
            try forbid(.command, Self.mapFields, messages: true)
            body = .command(Command(
                exec: ActionTemplate(try require("EXEC_STRING")), host: template("EXEC_HOST"),
                window: choice("WINDOW_TYPE", WindowType.self) ?? .permanentTerminal,
                terminalOptions: template("TERM_OPTS")))
        case .map:
            try forbid(.map, Self.commandFields, messages: true)
            body = .map(try require("MAP_ACTION"))
        case .message:
            try forbid(.message, Self.commandFields.union(Self.mapFields), messages: false)
            guard let messageClass = choice("TT_CLASS", MessageClass.self) else { throw ActionRecordError(message: "TT_CLASS is missing") }
            guard let scope = choice("TT_SCOPE", MessageScope.self) else { throw ActionRecordError(message: "TT_SCOPE is missing") }
            var arguments: [MessageArgument] = []
            for n in 0..<((fields.keys.compactMap(Self.messageArgument).max() ?? -1) + 1) {
                let prefix = "TT_ARG\(n)_"
                guard let mode = choice(prefix + "MODE", MessageArgumentMode.self) else {
                    if n == 0 { throw ActionRecordError(message: "\(prefix)MODE is missing") }
                    warn("\(prefix)MODE is missing; the arguments from it on are ignored")
                    break
                }
                let type = template(prefix + "VTYPE")
                guard type != nil || mode == .output else { throw ActionRecordError(message: "\(prefix)VTYPE is missing") }
                arguments.append(MessageArgument(
                    mode: mode, type: type ?? ActionTemplate(""),
                    representation: choice(prefix + "REP_TYPE", MessageValueType.self), value: template(prefix + "VALUE")))
            }
            body = .message(Message(messageClass: messageClass, scope: scope,
                                    operation: ActionTemplate(try require("TT_OPERATION")),
                                    file: template("TT_FILE"), arguments: arguments))
        }

        self.init(name: record.name, label: fields["LABEL"], summary: fields["DESCRIPTION"], icon: fields["ICON"],
                  directory: fields["CWD"], body: body, classes: list("ARG_CLASS"), types: list("ARG_TYPE"),
                  mode: choice("ARG_MODE", ArgumentMode.self) ?? .any, file: record.file, line: record.line)
        if let wanted = classes {
            let valid = wanted.intersection(["FILE", "BUFFER", "STRING"])
            if valid != wanted { warn("invalid value \"\(fields["ARG_CLASS"] ?? "")\" of ARG_CLASS") }
            classes = valid.isEmpty ? nil : valid
        }
        if let text = fields["ARG_COUNT"] {
            if let value = ArgumentCount(text) { count = value } else { warn("invalid value \"\(text)\" of ARG_COUNT") }
        }
        if let directory, !directory.hasPrefix("/") || directory.dropFirst().first?.isBlank == true {
            throw ActionRecordError(message: "CWD \"\(directory)\" is not an absolute path")
        }
    }
}
