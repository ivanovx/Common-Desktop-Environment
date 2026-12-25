// The action and data type database (DtDbLoad and what asks it: DtSvc
// ActionFind.c, ActionDb.c).

import Foundation

/// An argument of an action.
public enum ActionObject: Equatable, Sendable {
    /// A file name, or any other word.
    case file(String)
    case buffer(ActionBuffer)
}

/// Data that is not in a file. The action sees it as a temporary one.
public struct ActionBuffer: Equatable, Sendable {
    public var contents: [UInt8]
    /// A data type, when it is known.
    public var type: String?
    public var name: String?
    /// The action may change it.
    public var isWritable: Bool

    public init(contents: [UInt8], type: String? = nil, name: String? = nil, isWritable: Bool = false) {
        self.contents = contents
        self.type = type
        self.name = name
        self.isWritable = isWritable
    }
}

/// An argument whose type is known.
public struct TypedObject: Equatable, Sendable {
    public var object: ActionObject
    /// As it was given.
    public var name: String
    /// Absolute. Empty for a buffer until it has a file.
    public var path: String
    public var type: String
    public var isWritable: Bool
    /// The user typed it in a prompt that asked for a string, so it can
    /// hold several words.
    public var isRawText = false

    public var objectClass: String { if case .buffer = object { "BUFFER" } else { "FILE" } }
}

/// An action after its MAP_ACTION steps, ready to be planned.
public struct ResolvedAction: Equatable, Sendable {
    public var action: Action
    /// The label of the action that was asked for.
    public var label: String
}

public enum ActionError: Error, Equatable, Sendable, CustomStringConvertible {
    case noSuchAction(String)
    /// The action exists, but not for these arguments.
    case notForArguments(String)
    case tooManyMaps(String)
    case remoteHost(action: String, host: String)
    case cannotExecute(String)
    case terminalMissing(String)
    case temporaryFile(String)
    case message(String)

    public var description: String {
        switch self {
        case .noSuchAction(let name): "There is no action named \"\(name)\"."
        case .notForArguments(let name): "The action \"\(name)\" cannot be used with these arguments."
        case .tooManyMaps(let name):
            "The action \"\(name)\" leads to more than \(DesktopDatabase.maximumMaps) other actions. Check it for a loop in MAP_ACTION."
        case .remoteHost(let name, let host):
            "The action \"\(name)\" cannot be executed on host \"\(host)\".\nExecuting actions on a remote host is not supported."
        case .cannotExecute(let command): "\"\(command)\" cannot be executed. Check that it is installed and that you may run it."
        case .terminalMissing(let name): "The terminal emulator \"\(name)\" was not found."
        case .temporaryFile(let reason): "A temporary file could not be created: \(reason)"
        case .message(let text): text
        }
    }
}

public struct DesktopDatabase: Sendable {
    public static let maximumMaps = 100
    public static let defaultActionIcon = "Dtactn"

    public let dataTypes: DataTypes
    public let directories: [String]
    public let diagnostics: [DatabaseDiagnostic]
    /// Actions by name, in the order they are tried.
    private let actions: [String: [Action]]

    /// Reads the database that `environment` points to.
    public static func load(environment: Environment = ProcessInfo.processInfo.environment) -> DesktopDatabase {
        let directories = DatabasePath.directories(environment)
        var reader = DatabaseReader(kinds: kinds, environment: environment)
        for file in DatabasePath.files(in: directories) { reader.read(file: file) }
        return DesktopDatabase(reader, directories: directories)
    }

    public static let kinds: Set<String> = ["ACTION", "DATA_CRITERIA", "DATA_ATTRIBUTES"]

    public init(_ reader: DatabaseReader, directories: [String] = []) {
        var diagnostics = reader.diagnostics, byName: [String: [Action]] = [:], seen = Set<[String]>(), names: [String] = []
        for record in reader.records where record.kind == "ACTION" {
            func report(_ message: String) {
                diagnostics.append(DatabaseDiagnostic(file: record.file, line: record.line,
                                                      message: "ACTION \(record.name): \(message)"))
            }
            do {
                let action = try Action(record, warn: report)
                guard seen.insert(action.signature).inserted else { continue }
                if byName[action.name] == nil { names.append(action.name) }
                byName[action.name, default: []].append(action)
            } catch {
                report((error as? ActionRecordError)?.message ?? "\(error)")
            }
        }
        actions = byName.mapValues { list in
            list.enumerated().sorted {
                let a = $0.element.weight, b = $1.element.weight
                return a != b ? a > b : $0.offset < $1.offset
            }.map(\.element)
        }
        let ordered = actions
        dataTypes = DataTypes(criteria: reader.records.filter { $0.kind == "DATA_CRITERIA" },
                              attributes: reader.records.filter { $0.kind == "DATA_ATTRIBUTES" },
                              actions: names.compactMap { ordered[$0]?.last })
        self.diagnostics = diagnostics
        self.directories = directories
    }

    // MARK: about an action; the most general one with the name speaks for all

    public var actionNames: [String] { actions.keys.sorted() }
    public func actions(named name: String) -> [Action] { actions[name] ?? [] }
    public func exists(_ name: String) -> Bool { actions[name] != nil }
    public func label(of name: String) -> String? { actions[name]?.last?.displayLabel }
    public func summary(of name: String) -> String? { actions[name]?.last?.summary }
    public func icon(of name: String) -> String? { actions[name]?.last.map { $0.icon ?? Self.defaultActionIcon } }

    // MARK: choosing

    public func action(_ name: String, for arguments: Action.Arguments) -> Action? {
        actions[name]?.first { $0.accepts(arguments) }
    }

    /// The action for these objects, with MAP_ACTION followed.
    public func resolve(_ name: String, objects: [TypedObject]) throws -> ResolvedAction {
        let first = objects.first
        let arguments = Action.Arguments(objectClass: first?.objectClass, type: first?.type,
                                         isWritable: first?.isWritable ?? true, count: objects.count)
        var current = name, label: String?
        for _ in 0...Self.maximumMaps {
            guard let found = action(current, for: arguments) else {
                throw exists(current) ? ActionError.notForArguments(current) : ActionError.noSuchAction(current)
            }
            label = label ?? found.displayLabel
            guard case .map(let next) = found.body else { return ResolvedAction(action: found, label: label ?? name) }
            current = next
        }
        throw ActionError.tooManyMaps(name)
    }

    // MARK: arguments

    /// Finds the type of an argument. Relative names start at `directory`.
    public func type(_ object: ActionObject, directory: String) -> TypedObject {
        switch object {
        case .file(let name):
            let path = Self.absolute(name, in: directory)
            // The type is that of the file at the end of the links.
            let target = realpath(path, nil).map { pointer in
                defer { free(pointer) }
                return String(cString: pointer)
            }
            let status = fileStatus(path)
            return TypedObject(object: object, name: name, path: path,
                               type: name.isEmpty ? DataTypes.unknown : dataTypes.type(ofFile: target ?? path),
                               isWritable: status.map { $0.st_mode & 0o222 != 0 } ?? true)
        case .buffer(let buffer):
            return TypedObject(object: object, name: buffer.name ?? "", path: "",
                               type: buffer.type ?? dataTypes.type(ofBuffer: buffer.contents, name: buffer.name),
                               isWritable: buffer.isWritable)
        }
    }

    static func absolute(_ name: String, in directory: String) -> String {
        guard !name.isEmpty, !name.hasPrefix("/") else { return name }
        if name.hasPrefix("~/") { return ProcessInfo.processInfo.environment.home + name.dropFirst() }
        var rest = Substring(name)
        while rest.hasPrefix("./") { rest = rest.dropFirst(2) }
        if rest == "." || rest.isEmpty { return directory }
        return (directory == "/" ? "" : directory) + "/" + rest
    }
}
