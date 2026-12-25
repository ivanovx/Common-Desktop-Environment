import Foundation

/// Дефиниция на ACTION от `.dt` файл (напр. `ACTION Dtterm { TYPE COMMAND  EXEC_STRING ... }`).
public struct ActionDefinition: Equatable, Sendable {
    public var name: String
    public var label: String?
    public var type: String
    public var execString: String?
    public var mapAction: String?
}

/// Превежда имената в PUSH_ACTION/DROP_ACTION до команда за shell.
/// Вместо libDtSvc (DtActionInvoke) чете самите ACTION записи и подменя `%Arg_N%`.
public struct ActionRegistry: Sendable {
    public private(set) var definitions: [String: ActionDefinition] = [:]

    public init(records: [FpRecord] = []) {
        for r in records where r.kind == "ACTION" {
            definitions[r.name] = ActionDefinition(
                name: r.name,
                label: r.value("LABEL"),
                type: (r.value("TYPE") ?? "COMMAND").uppercased(),
                execString: r.value("EXEC_STRING"),
                mapAction: r.value("MAP_ACTION"))
        }
    }

    public static func load(using loader: FpLoader, diagnostics: inout [FpDiagnostic]) -> ActionRegistry {
        ActionRegistry(records: loader.loadRecords(fileExtension: "dt", diagnostics: &diagnostics))
    }

    public func label(for action: PanelAction) -> String? { definitions[action.name]?.label }

    /// Команда за `/bin/sh -c`. Непознато действие се третира като програма (напр. `xterm`).
    public func shellCommand(for action: PanelAction, extraFiles: [String] = []) -> String {
        let args = action.arguments + extraFiles
        var name = action.name
        var depth = 0
        while let def = definitions[name], def.type == "MAP", let next = def.mapAction, depth < 8 {
            name = next
            depth += 1
        }
        if let def = definitions[name], let exec = def.execString {
            return Self.substitute(exec, args: args)
        }
        // TT_MSG actions (Dtmail, LockDisplay, Trash, ...) have no command of
        // their own: dtaction sends the ToolTalk request they describe.
        if let def = definitions[name], def.type == "TT_MSG" {
            return (["/usr/dt/bin/dtaction", Self.shellQuote(name)] + args.map(Self.shellQuote))
                .joined(separator: " ")
        }
        return ([Self.shellQuote(name)] + args.map(Self.shellQuote)).joined(separator: " ")
    }

    public static func shellQuote(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// `%Arg_1%`, `%Arg_1"Подкана"%`, `%(File)Arg_2"..."%`, `%Arg_n%`, `%Args%`.
    static func substitute(_ template: String, args: [String]) -> String {
        let pattern = "%(?:\\([A-Za-z_]+\\))?(Args|Arg_n|Arg_(\\d+))(?:\"[^\"]*\")?%"
        guard let re = try? NSRegularExpression(pattern: pattern) else { return template }
        let ns = template as NSString
        var result = template
        let matches = re.matches(in: template, range: NSRange(location: 0, length: ns.length))
        for m in matches.reversed() {
            let which = ns.substring(with: m.range(at: 1))
            var replacement = ""
            if which == "Args" || which == "Arg_n" {
                replacement = args.map(shellQuote).joined(separator: " ")
            } else if m.range(at: 2).location != NSNotFound,
                      let n = Int(ns.substring(with: m.range(at: 2))), n >= 1, n <= args.count {
                replacement = shellQuote(args[n - 1])
            }
            if let r = Range(m.range, in: result) { result.replaceSubrange(r, with: replacement) }
        }
        return result
    }
}
