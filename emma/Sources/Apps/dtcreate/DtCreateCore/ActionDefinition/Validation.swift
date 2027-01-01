import Foundation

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
