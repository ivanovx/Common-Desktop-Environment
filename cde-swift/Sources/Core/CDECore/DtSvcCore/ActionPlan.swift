// An action and its arguments become a command or a message (DtSvc
// Action.c, ActionTt.c: the substitution of keywords). Nothing is run here.

import Foundation

/// A question for the user before the action starts.
public struct ActionQuestion: Equatable, Sendable {
    public var prompt: String
    /// The argument it fills; nil for an answer that is only text.
    public var argument: Int?
    public var isFile: Bool
}

public struct CommandPlan: Equatable, Sendable {
    public var arguments: [String]
    public var window: WindowType
    /// After the name of the terminal emulator, before `-e`.
    public var terminalOptions: [String]
    public var title: String
    public var directory: String
    /// EXEC_HOST, when it is given.
    public var hosts: [String]

    public init(arguments: [String], window: WindowType, terminalOptions: [String] = [], title: String,
                directory: String, hosts: [String] = []) {
        self.arguments = arguments
        self.window = window
        self.terminalOptions = terminalOptions
        self.title = title
        self.directory = directory
        self.hosts = hosts
    }
}

public struct MessagePlan: Equatable, Sendable {
    public enum Value: Equatable, Sendable { case none, text(String), bytes([UInt8]), integer(Int32) }
    public struct Argument: Equatable, Sendable {
        public var mode: MessageArgumentMode
        public var type: String
        public var value: Value
        /// The argument of the action that the value comes from.
        public var source: Int?
    }
    public var messageClass: MessageClass
    public var scope: MessageScope
    public var operation: String
    public var file: String?
    public var arguments: [Argument]
}

public enum ActionPlan: Equatable, Sendable { case command(CommandPlan), message(MessagePlan) }

public extension Action {
    /// The fields with keywords, in the order the answers are used.
    private var templates: [ActionTemplate] {
        switch body {
        case .command(let command): [command.host, command.exec, command.terminalOptions].compactMap { $0 }
        case .message(let message):
            [message.operation] + [message.file].compactMap { $0 } + message.arguments.map(\.type)
                + message.arguments.compactMap(\.value)
        case .map: []
        }
    }

    var arity: ActionArity { ActionTemplate.arity(of: templates) }

    /// What to ask when there are `count` arguments.
    func questions(for count: Int) -> [ActionQuestion] {
        var asked = Set<Int>(), result: [ActionQuestion] = []
        for keyword in templates.flatMap(\.keywords) {
            guard let prompt = keyword.prompt else { continue }
            switch keyword.subject {
            case .answer: result.append(ActionQuestion(prompt: prompt, argument: nil, isFile: false))
            case .argument(let n) where n > count && asked.insert(n).inserted:
                result.append(ActionQuestion(prompt: prompt, argument: n, isFile: keyword.isFile))
            case .arguments where count == 0 && asked.insert(1).inserted:
                result.append(ActionQuestion(prompt: prompt, argument: 1, isFile: keyword.isFile))
            default: break
            }
        }
        return result
    }

    /// How many of `count` arguments, from the end, nothing refers to.
    func unusedArguments(of count: Int) -> Int {
        var last = 0
        for keyword in templates.flatMap(\.keywords) {
            switch keyword.subject {
            case .arguments: return 0
            case .argument(let n): last = max(last, n)
            default: break
            }
        }
        return max(0, count - last)
    }
}

/// The names that %LocalHost% and the others stand for.
public struct ActionHosts: Equatable, Sendable {
    public var local: String
    public var database: String
    public var display: String
    public var session: String

    public init(local: String = HostNames.local, database: String? = nil, display: String? = nil, session: String? = nil) {
        self.local = local
        self.database = database ?? local
        self.display = display ?? local
        self.session = session ?? local
    }

    public init(environment: Environment) {
        self.init(display: HostNames.display(environment["DISPLAY"]), session: environment.nonEmpty("SESSION_SVR"))
    }
}

public struct ActionPlanner: Sendable {
    public var dataTypes: DataTypes
    public var hosts: ActionHosts

    public init(dataTypes: DataTypes, hosts: ActionHosts) {
        self.dataTypes = dataTypes
        self.hosts = hosts
    }

    /// `objects` hold the answers for `Arg_n` already; a missing one is nil.
    /// `answers` are the texts for the other questions, in their order.
    public func plan(_ resolved: ResolvedAction, objects: [TypedObject?], answers: [String] = [],
                     directory: String, terminalOptions: [String] = []) -> ActionPlan? {
        var binding = Binding(objects: objects, answers: answers, hosts: hosts, dataTypes: dataTypes)
        switch resolved.action.body {
        case .map: return nil
        case .command(let command):
            // Answers belong to the fields in this order.
            let hosts = command.host.map { binding.text($0, .names) } ?? ""
            let words = binding.words(command.exec)
            let options = command.terminalOptions.map { binding.words($0) } ?? []
            return .command(CommandPlan(
                arguments: words, window: command.window, terminalOptions: options + terminalOptions, title: resolved.label,
                directory: resolved.action.directory ?? Self.directory(of: objects) ?? directory,
                hosts: hosts.split(separator: ",").map { String($0).trimmedBlanks }.filter { !$0.isEmpty }))
        case .message(let message):
            let operation = binding.text(message.operation, .names)
            let file = message.file.map { binding.text($0, .paths) }
            let types = message.arguments.map { binding.text($0.type, .types) }
            let values = message.arguments.map { binding.value($0) }
            return .message(MessagePlan(
                messageClass: message.messageClass, scope: message.scope, operation: operation,
                file: file.flatMap { $0.isEmpty ? nil : $0 },
                arguments: zip(message.arguments, zip(types, values)).map {
                    MessagePlan.Argument(mode: $0.mode, type: $1.0, value: $1.1.0, source: $1.1.1)
                }))
        }
    }

    /// A command without CWD runs where its first file is.
    private static func directory(of objects: [TypedObject?]) -> String? {
        guard let object = objects.lazy.compactMap({ $0 }).first, object.objectClass == "FILE", !object.isRawText,
              object.path.hasPrefix("/") else { return nil }
        if isDirectory(object.path) { return object.path }
        let parent = (object.path as NSString).deletingLastPathComponent
        return fileExists(object.path) && isDirectory(parent) ? parent : nil
    }
}

private struct Binding {
    enum Form { case names, paths, types }

    let objects: [TypedObject?]
    let hosts: ActionHosts
    let dataTypes: DataTypes
    private var answers: ArraySlice<String>
    private var used = Set<Int>()

    init(objects: [TypedObject?], answers: [String], hosts: ActionHosts, dataTypes: DataTypes) {
        self.objects = objects
        self.hosts = hosts
        self.dataTypes = dataTypes
        self.answers = answers[...]
    }

    private enum Value { case words([String]), raw(String) }

    private mutating func value(_ keyword: ActionKeyword, _ form: Form) -> Value {
        func text(_ object: TypedObject) -> String {
            switch form {
            case .types: return dataTypes.attribute("MEDIA", of: object.type, file: object.path) ?? object.type
            case .paths: return object.path
            case .names: return keyword.isFile && !object.isRawText ? object.path : object.name
            }
        }
        switch keyword.subject {
        case .localHost: return .words([hosts.local])
        case .databaseHost: return .words([hosts.database])
        case .displayHost: return .words([hosts.display])
        case .sessionHost: return .words([hosts.session])
        case .answer: return .raw(answers.popFirst() ?? "")
        case .argument(let n):
            used.insert(n - 1)
            guard objects.indices.contains(n - 1), let object = objects[n - 1] else { return .words([]) }
            return object.isRawText && form == .names ? .raw(object.name) : .words([text(object)])
        case .arguments:
            return .words(objects.enumerated().compactMap { index, object in
                used.contains(index) ? nil : object.map(text)
            })
        }
    }

    mutating func words(_ template: ActionTemplate) -> [String] {
        var builder = WordBuilder()
        for piece in template.pieces {
            switch piece {
            case .text(let text): builder.text(text)
            case .keyword(let keyword):
                switch value(keyword, .names) {
                case .words(let words): builder.insert(words)
                case .raw(let text): builder.text(text)
                }
            }
        }
        return builder.finish()
    }

    mutating func text(_ template: ActionTemplate, _ form: Form) -> String {
        var result = ""
        for piece in template.pieces {
            switch piece {
            case .text(let text): result += text
            case .keyword(let keyword):
                switch value(keyword, form) {
                case .words(let words): result += words.joined(separator: " ")
                case .raw(let text): result += text
                }
            }
        }
        return result
    }

    /// The value of a message argument and the argument it comes from.
    mutating func value(_ argument: MessageArgument) -> (MessagePlan.Value, Int?) {
        guard let template = argument.value else { return (.none, nil) }
        var source: Int?
        if case .argument(let n)? = template.keywords.first?.subject { source = n }
        if template.pieces.count == 1, let n = source, objects.indices.contains(n - 1),
           case .buffer(let buffer)? = objects[n - 1]?.object, argument.representation != .integer {
            used.insert(n - 1)
            return (.bytes(buffer.contents), source)
        }
        var text = ""
        for piece in template.pieces {
            switch piece {
            case .text(let part): text += part
            case .keyword(let keyword):
                if case .argument(let n) = keyword.subject, objects.indices.contains(n - 1), let object = objects[n - 1] {
                    used.insert(n - 1)
                    // The receiver works in another directory, but a word
                    // that is not a file must stay as it is.
                    text += keyword.isFile && !object.isRawText && fileExists(object.path) ? object.path : object.name
                } else {
                    switch value(keyword, .names) {
                    case .words(let words): text += words.joined(separator: " ")
                    case .raw(let raw): text += raw
                    }
                }
            }
        }
        switch argument.representation {
        case .integer?: return (.integer(Int32(truncatingIfNeeded: strtol(text, nil, 0))), source)
        case .buffer?: return (.bytes(Array(text.utf8)), source)
        case .undefined?, .string?, nil: return (.text(text), source)
        }
    }
}
