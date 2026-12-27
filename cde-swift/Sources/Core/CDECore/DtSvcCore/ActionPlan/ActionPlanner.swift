import Foundation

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
