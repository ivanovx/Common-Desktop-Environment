import Foundation

/// How the command of an action runs (`CA_WT_*`).
public enum WindowType: Int, CaseIterable, Equatable, Sendable {
    case graphical, terminal, permanentTerminal, noOutput

    public var label: String {
        switch self {
        case .graphical: "Graphical (X-Window)"
        case .terminal: "Terminal (Auto-Close)"
        case .permanentTerminal: "Terminal (Manual Close)"
        case .noOutput: "No Output"
        }
    }

    /// WINDOW_TYPE in the action database.
    public var keyword: String {
        switch self {
        case .graphical, .noOutput: "NO_STDIO"
        case .terminal: "TERMINAL"
        case .permanentTerminal: "PERM_TERMINAL"
        }
    }

    init(keyword: String) {
        switch keyword {
        case "TERMINAL": self = .terminal
        case "PERM_TERMINAL": self = .permanentTerminal
        default: self = .graphical
        }
    }
}

/// How CONTENT compares the bytes of a file (`CA_FT_CNT*`).
public enum ContentType: String, CaseIterable, Equatable, Sendable {
    case string, byte, short, long

    public var label: String {
        switch self {
        case .string: "String"
        case .byte: "Byte (Hex)"
        case .short: "Short (Decimal)"
        case .long: "Long (Decimal)"
        }
    }
}

/// On, off or either, for one permission of a datatype.
public enum Permission: Equatable, Sendable {
    case on, off, either
}

/// The MODE of a datatype: folder or file and the permissions
/// (`GetPermissionsPattern`).
public struct PermissionPattern: Equatable, Sendable {
    public var isFolder = false
    /// False when the permissions are no characteristic of the datatype.
    public var checksPermissions = false
    public var read = Permission.either, write = Permission.either, execute = Permission.either

    public init(isFolder: Bool = false, checksPermissions: Bool = false, read: Permission = .either,
                write: Permission = .either, execute: Permission = .either) {
        self.isFolder = isFolder
        self.checksPermissions = checksPermissions
        self.read = read
        self.write = write
        self.execute = execute
    }

    public var text: String {
        var text = isFolder ? "d" : "!d"
        guard checksPermissions else { return text }
        for (letter, permission) in [("r", read), ("w", write), ("x", execute)] {
            switch permission {
            case .on: text += "&" + letter
            case .off: text += "&!" + letter
            case .either: break
            }
        }
        return text
    }

    /// The pattern again from MODE, as the dialog shows it (`init_FileCharacteristics_dialog_fields`).
    public init(_ text: String) {
        let terms = text.split(separator: "&").map { $0.trimmingCharacters(in: .whitespaces) }
        isFolder = !terms.contains("!d") && terms.contains("d")
        func permission(_ letter: String) -> Permission {
            terms.contains("!" + letter) ? .off : terms.contains(letter) ? .on : .either
        }
        read = permission("r")
        write = permission("w")
        execute = permission("x")
        checksPermissions = [read, write, execute].contains { $0 != .either }
    }
}

/// A datatype that the action opens (`FiletypeData`).
public struct Datatype: Equatable, Sendable {
    public var name: String
    public var icon: String
    public var help = ""
    public var printCommand = ""
    /// NAME_PATTERN or PATH_PATTERN; empty when the name does not matter.
    public var pattern = ""
    public var permissions = PermissionPattern()
    public var contents = ""
    public var contentType = ContentType.string
    public var contentStart = 0

    public static let defaultIcon = "Dtdata"

    public init(name: String, icon: String = Datatype.defaultIcon) {
        self.name = name
        self.icon = icon
    }

    /// The text of "Identifying Characteristics" (`ParseAndUpdateID`).
    public var characteristics: String {
        var lines: [String] = []
        if !pattern.isEmpty { lines.append("Name Pattern: " + pattern) }
        lines.append("Permission Pattern: " + permissions.text)
        if !contents.isEmpty { lines.append("Contents: " + contents) }
        return lines.joined(separator: "\n")
    }
}

/// The action that Create Action makes (`ActionData`).
public struct ActionDefinition: Equatable, Sendable {
    public var name = ""
    public var icon = ActionDefinition.defaultIcon
    public var command = ""
    public var help = ""
    /// "When Action Opens, Ask Users for": the prompt of the first argument.
    public var prompt = ""
    public var windowType = WindowType.graphical
    public var datatypes: [Datatype] = []
    /// "Dropable Datatypes: Only Above List" (`CA_DF_ONLYFTFILES`).
    public var onlyListedDatatypes = false

    public static let defaultIcon = "Dtactn"

    public init() {}

    /// The name in file names: spaces become "_" (`ReplaceSpaces`).
    public var fileName: String { Self.fileName(name) }

    public static func fileName(_ name: String) -> String { name.replacingOccurrences(of: " ", with: "_") }

    /// A name for the next datatype of this action (`activateCB_add_filetype`).
    public var nextDatatypeName: String { "\(name)_FILE_\(datatypes.count + 1)" }
}

/// What may be wrong before the action is saved.
public enum DefinitionProblem: Error, Equatable {
    case missingName, illegalName, missingCommand, missingVariable, emptyDatatypeList
    case missingDatatypeName, illegalDatatypeName, duplicateDatatypeName, missingCharacteristics
    case noCharacteristic, missingNamePattern, missingContents

    public var message: String {
        switch self {
        case .missingName: "The Action Name is missing.\nPlease enter a name in the 'Action Name' field."
        case .illegalName:
            "The Action Name contains one or more illegal\ncharacters.\nThe following characters should not be used in a name:\n  "
                + Validation.illegalCharacters.map(String.init).joined(separator: " ")
        case .missingCommand:
            "The execute command is missing.\nPlease enter a command in the\n'Command When Action Is Opened (Double-clicked)' field."
        case .missingVariable:
            "A variable name is missing in the\n'Command When Action Is Opened (Double-clicked)' field.\n"
                + "Add a variable name for the label you have entered\nin the 'When Action Opens, Ask Users for' field.\n"
                + "Valid variable names are $*, $1, $2, ..., $9."
        case .emptyDatatypeList:
            "The 'Datatypes That Use This Action' list is empty.\nYou have selected 'Only Above List' in the\n"
                + "'Dropable Datatypes' field.\nChange the Dropable Datatype choice to 'All Datatypes'\n"
                + "or add at least one datatype to the list."
        case .missingDatatypeName: "The Datatype Family Name is missing.\nEnter a name in the 'Name of Datatype Family' field."
        case .illegalDatatypeName:
            "The 'Name of Datatype Family' field contains one or more\nillegal characters.\n"
                + "The following characters should not be used in a name:\n  "
                + Validation.illegalCharacters.map(String.init).joined(separator: " ")
        case .duplicateDatatypeName:
            "A Datatype Family with this name already exists.\nPlease change the name in the 'Name of Datatype Family'\nfield."
        case .missingCharacteristics:
            "The Identifying Characteristics are missing.\nYou must specify the characteristics before the datatype\n"
                + "can be created. Select the Edit button next to the\nIdentifying Characteristics list to specify the characteristics."
        case .noCharacteristic:
            "An identifying characteristic has not been selected.\nSelect one or more of the characteristics\n"
                + "(Name Pattern, Permissions Pattern, or Contents)."
        case .missingNamePattern: "Name Pattern is missing.\nIf Name Pattern is selected, a name pattern\nmust be entered."
        case .missingContents:
            "Contents Pattern is missing.\nIf Contents is selected, then the Pattern field\nunder Contents must be filled in."
        }
    }
}

/// The checks of `CreateActionAppShellCheckFields` and `AddFiletypeCheckFields`.
public enum Validation {
    public static let illegalCharacters = Array("/\\\"';()~!${}<>#@|&")

    public static func isLegal(_ name: String) -> Bool { !name.contains { illegalCharacters.contains($0) } }

    public static func check(_ action: ActionDefinition) -> DefinitionProblem? {
        let name = action.name.trimmingCharacters(in: .whitespaces)
        if name.isEmpty { return .missingName }
        if !isLegal(name) { return .illegalName }
        if action.command.trimmingCharacters(in: .whitespaces).isEmpty { return .missingCommand }
        if !action.prompt.isEmpty, !action.command.contains("$") { return .missingVariable }
        if action.onlyListedDatatypes, action.datatypes.isEmpty { return .emptyDatatypeList }
        return nil
    }

    /// `others`: the names of the other datatypes of the action.
    public static func check(_ datatype: Datatype, others: [String]) -> DefinitionProblem? {
        let name = datatype.name.trimmingCharacters(in: .whitespaces)
        if name.isEmpty { return .missingDatatypeName }
        if !isLegal(name) || name.contains(" ") { return .illegalDatatypeName }
        if others.contains(name) { return .duplicateDatatypeName }
        return nil
    }

    /// `FileCharCheckFields`; `usesName` and `usesContents` are the toggles.
    public static func checkCharacteristics(usesName: Bool, pattern: String, usesPermissions: Bool, usesContents: Bool,
                                            contents: String) -> DefinitionProblem? {
        if !usesName, !usesPermissions, !usesContents { return .noCharacteristic }
        if usesName, pattern.trimmingCharacters(in: .whitespaces).isEmpty { return .missingNamePattern }
        if usesContents, contents.trimmingCharacters(in: .whitespaces).isEmpty { return .missingContents }
        return nil
    }
}
