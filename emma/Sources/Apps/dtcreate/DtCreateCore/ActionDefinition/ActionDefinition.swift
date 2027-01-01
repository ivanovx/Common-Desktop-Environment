import Foundation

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
