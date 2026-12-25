import Foundation

/// EXEC_STRING: "$1" in the command of the dialog is "%Arg_1%" in the
/// database, and the prompt goes with the first argument: %Arg_1"File:"%.
public enum ExecString {
    /// `MakeExecString`.
    public static func make(_ command: String, prompt: String = "") -> String {
        var result = "", promptDone = prompt.isEmpty
        var characters = command[...]
        while let first = characters.first {
            characters = characters.dropFirst()
            guard first == "$", let next = characters.first, next == "*" || ("1"..."9").contains(next) else {
                result.append(first)
                continue
            }
            characters = characters.dropFirst()
            result += next == "*" ? "%Args" : "%Arg_\(next)"
            if !promptDone {
                result += "\"\(prompt)\""
                promptDone = true
            }
            result += "%"
        }
        return result
    }

    /// `ProcessExecString`: the command with $ variables and the prompt.
    public static func split(_ exec: String) -> (command: String, prompt: String) {
        var command = "", prompt = ""
        var rest = exec[...]
        while let start = rest.range(of: "%Arg") {
            command += rest[..<start.lowerBound]
            let after = rest[start.upperBound...]
            // %Arg_N, %Args, each perhaps with "prompt", up to the closing %.
            var cursor = after.startIndex, variable: String?
            if after.first == "_", let digit = after.dropFirst().first, ("1"..."9").contains(digit) {
                variable = "$\(digit)"
                cursor = after.index(after.startIndex, offsetBy: 2)
            } else if after.first == "s" {
                variable = "$*"
                cursor = after.index(after: after.startIndex)
            }
            var tail = after[cursor...]
            if variable != nil, tail.first == "\"", let close = tail.dropFirst().firstIndex(of: "\"") {
                let text = String(tail[tail.index(after: tail.startIndex)..<close])
                if prompt.isEmpty { prompt = text }
                tail = tail[tail.index(after: close)...]
            }
            if let variable, tail.first == "%" {
                command += variable
                rest = tail.dropFirst()
            } else {
                command += "%Arg"
                rest = after
            }
        }
        command += rest
        return (command, prompt)
    }
}

/// The number in the "$KEY:" line, which tells whether a file was changed
/// after Create Action wrote it (`CalculateMagicCookie`).
public enum MagicCookie {
    static let headerLines = 13

    public static func compute(_ bytes: [UInt8]) -> Int {
        var sum: Int32 = 0, lines = 0, words = 0, characters = 0
        var previous: Int32 = 48, inWord = false, index = 0
        while index < bytes.count {
            let byte = bytes[index]
            index += 1
            if byte == UInt8(ascii: "#") {
                // A comment and its newline do not count.
                while index < bytes.count, bytes[index] != 10 { index += 1 }
                index += 1
                continue
            }
            let value = Int32(byte)
            sum = sum &+ value &* (previous % 10)
            previous = value
            characters += 1
            if byte == 10 { lines += 1 }
            if byte == 32 || byte == 10 || byte == 9 {
                inWord = false
            } else if !inWord {
                inWord = true
                words += 1
            }
        }
        let id = 2999 * lines + 353 * words + 113 * characters + Int(sum)
        return id % 10000 // As C's %, negative stays negative.
    }

    /// Puts the cookie of `text` into its "$KEY: nnnnn" line (`SetCookie`).
    public static func stamp(_ text: String) -> String {
        let cookie = String(compute(Array(text.utf8)))
        var lines = text.components(separatedBy: "\n")
        for index in lines.indices.prefix(headerLines) {
            guard let key = lines[index].range(of: "$KEY: ") else { continue }
            let old = lines[index][key.upperBound...]
            let width = max(5, cookie.count)
            let padded = cookie.padding(toLength: width, withPad: " ", startingAt: 0)
            lines[index] = String(lines[index][..<key.upperBound]) + padded + old.dropFirst(min(width, old.count))
            break
        }
        return lines.joined(separator: "\n")
    }

    public enum Check: Equatable {
        case good, missing, altered
    }

    /// `CheckCookie`.
    public static func check(_ text: String) -> Check {
        for line in text.components(separatedBy: "\n").prefix(headerLines) {
            guard let key = line.range(of: "$KEY:") else { continue }
            let number = line[key.upperBound...].trimmingCharacters(in: .whitespaces)
            guard let old = Int(number.prefix { $0 == "-" || $0.isNumber }) else { return .altered }
            return old == compute(Array(text.utf8)) ? .good : .altered
        }
        return .missing
    }
}

/// The action and datatype definition file in ~/.dt/types (`WriteDefinitionFile`,
/// `GetActionData`).
public enum DefinitionFile {
    public enum ReadError: Error, Equatable {
        case notCreateAction, altered, unreadable

        public var message: String {
            switch self {
            case .notCreateAction: "Create Action can only edit files that were created\nand edited by Create Action."
            case .altered:
                "Could not load the file because it has been altered by some\nother means other than Create Action.  "
                    + "This could have been caused\nby modifying the file with a text editor or some other tool."
            case .unreadable: "Could not parse the following file:"
            }
        }
    }

    static let header = """
        ######################################################################
        #
        #    Common Desktop Environment (CDE)
        #
        #    Action and DataType Definition File
        #
        #      Generated by the CreateAction tool
        #
        #      $Revision: 1.0
        #
        #      $KEY: nnnnn
        #
        ######################################################################
        #
        #    WARNING:
        #
        #    This file was generated by the CDE CreateAction tool.
        #    If this file is modified by some other tool, such as vi,
        #    the CreateAction tool will no longer be able to load and
        #    update this file.  For this reason, changes to this file
        #    should be handled through CreateAction whenever possible.
        #
        ######################################################################


        """

    /// `actionIcon` and `datatypeIcons`: the ICON names, which differ from
    /// the chosen ones when the icons were copied to ~/.dt/icons.
    public static func text(_ action: ActionDefinition, actionIcon: String? = nil, datatypeIcons: [String: String] = [:]) -> String {
        var out = header
        func stanza(_ kind: String, _ name: String, _ fields: [(String, String)]) {
            out += "\(kind) \(name)\n{\n"
            for (key, value) in fields where !value.isEmpty {
                out += "     " + key.padding(toLength: max(14, key.count + 1), withPad: " ", startingAt: 0) + value + "\n"
            }
            out += "}\n\n"
        }
        var fields: [(String, String)] = [("LABEL", action.name), ("TYPE", "COMMAND"),
                                          ("EXEC_STRING", ExecString.make(action.command, prompt: action.prompt)),
                                          ("ICON", actionIcon ?? action.icon), ("WINDOW_TYPE", action.windowType.keyword)]
        if action.onlyListedDatatypes, !action.datatypes.isEmpty {
            fields.append(("ARG_TYPE", action.datatypes.map(\.name).joined(separator: ",")))
        }
        fields.append(("DESCRIPTION", oneLine(action.help)))
        stanza("ACTION", action.fileName, fields)

        for datatype in action.datatypes {
            stanza("DATA_ATTRIBUTES", datatype.name, [
                ("ACTIONS", datatype.printCommand.isEmpty ? "Open" : "Open,Print"),
                ("ICON", datatypeIcons[datatype.name] ?? datatype.icon), ("DESCRIPTION", oneLine(datatype.help)),
            ])
            stanza("DATA_CRITERIA", datatype.name + "A", [
                ("DATA_ATTRIBUTES_NAME", datatype.name), ("MODE", datatype.permissions.text), ("PATH_PATTERN", datatype.pattern),
                ("CONTENT", datatype.contents.isEmpty ? "" : "\(datatype.contentStart) \(datatype.contentType.rawValue) \(datatype.contents)"),
            ])
            stanza("ACTION", "Open", [("ARG_TYPE", datatype.name), ("TYPE", "MAP"), ("MAP_ACTION", action.fileName), ("LABEL", "Open")])
            if !datatype.printCommand.isEmpty {
                stanza("ACTION", datatype.name + "_PRINT", [
                    ("TYPE", "COMMAND"), ("EXEC_STRING", ExecString.make(datatype.printCommand)), ("WINDOW_TYPE", "NO_STDIO"),
                ])
                stanza("ACTION", "Print", [("ARG_TYPE", datatype.name), ("TYPE", "MAP"),
                                           ("MAP_ACTION", datatype.name + "_PRINT"), ("LABEL", "Print")])
            }
        }
        return MagicCookie.stamp(out)
    }

    /// A value of the database is one line; a backslash continues it.
    static func oneLine(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: " \\\n                   ")
    }

    struct Stanza {
        var kind: String, name: String
        var fields: [(key: String, value: String)] = []
        func value(_ key: String) -> String? { fields.first { $0.key == key }?.value }
    }

    /// The stanzas of a database file; "\" at the end of a line joins the next.
    static func stanzas(_ text: String) -> [Stanza] {
        var result: [Stanza] = [], current: Stanza?, pending = ""
        for raw in text.components(separatedBy: "\n") {
            var line = pending + raw.trimmingCharacters(in: .whitespaces)
            pending = ""
            if line.hasPrefix("#") || line.isEmpty { continue }
            if line.hasSuffix("\\") {
                line.removeLast()
                pending = line.trimmingCharacters(in: .whitespaces) + " "
                continue
            }
            if line == "{" { continue }
            if line == "}" {
                if let current { result.append(current) }
                current = nil
                continue
            }
            let key = String(line.prefix { !$0.isWhitespace })
            let value = line.dropFirst(key.count).trimmingCharacters(in: .whitespaces)
            if current == nil {
                current = Stanza(kind: key, name: value)
            } else {
                current?.fields.append((key, value))
            }
        }
        return result
    }

    /// The action again from its file (`OpenDefinitionFile`). A file that
    /// was changed by hand is read only when `acceptsChanges`.
    public static func read(_ text: String, acceptsChanges: Bool = false) throws -> ActionDefinition {
        switch MagicCookie.check(text) {
        case .missing: throw ReadError.notCreateAction
        case .altered where !acceptsChanges: throw ReadError.altered
        default: break
        }
        let stanzas = stanzas(text)
        guard let main = stanzas.first, main.kind == "ACTION", main.value("TYPE") == "COMMAND",
              let exec = main.value("EXEC_STRING"), main.value("WINDOW_TYPE") != nil else { throw ReadError.unreadable }
        var action = ActionDefinition()
        action.name = main.value("LABEL") ?? main.name
        action.icon = main.value("ICON") ?? ActionDefinition.defaultIcon
        (action.command, action.prompt) = ExecString.split(exec)
        action.help = main.value("DESCRIPTION") ?? ""
        action.windowType = WindowType(keyword: main.value("WINDOW_TYPE") ?? "")
        action.onlyListedDatatypes = main.value("ARG_TYPE") != nil

        let printCommands = Dictionary(stanzas.filter { $0.kind == "ACTION" && $0.name.hasSuffix("_PRINT") }
            .map { ($0.name, $0.value("EXEC_STRING") ?? "") }, uniquingKeysWith: { a, _ in a })
        let criteria = Dictionary(stanzas.filter { $0.kind == "DATA_CRITERIA" }.compactMap { stanza in
            stanza.value("DATA_ATTRIBUTES_NAME").map { ($0, stanza) }
        }, uniquingKeysWith: { a, _ in a })
        for attributes in stanzas where attributes.kind == "DATA_ATTRIBUTES" {
            guard attributes.value("ACTIONS") != nil, let criterion = criteria[attributes.name] else { throw ReadError.unreadable }
            var datatype = Datatype(name: attributes.name, icon: attributes.value("ICON") ?? Datatype.defaultIcon)
            datatype.help = attributes.value("DESCRIPTION") ?? ""
            datatype.pattern = criterion.value("PATH_PATTERN") ?? criterion.value("NAME_PATTERN") ?? ""
            datatype.permissions = PermissionPattern(criterion.value("MODE") ?? "!d")
            if let content = criterion.value("CONTENT") {
                // `ProcessContents`: start, type and the pattern.
                let words = content.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
                guard words.count == 3, let start = Int(words[0]), let type = ContentType(rawValue: String(words[1])) else {
                    throw ReadError.unreadable
                }
                (datatype.contentStart, datatype.contentType, datatype.contents) = (start, type, String(words[2]))
            }
            if let print = printCommands[attributes.name + "_PRINT"] { datatype.printCommand = ExecString.split(print).command }
            action.datatypes.append(datatype)
        }
        return action
    }

    /// The executable file in the home folder that stands for the action
    /// (`WriteActionFile`).
    public static let actionFileText = """
        ################################################
        #
        #  action
        #
        #  Common Desktop Environment (CDE)
        #
        ################################################

        # This file represents a CDE Dt action.  The contents of the file do
        # not matter; however, the file must have executable permission and the
        # name of the file must match an entry in the action database (*.dt files).
        #
        # For more information on Dt actions, see the CDE Dt manuals.

        echo "Common Desktop Environment Dt action"

        """
}
