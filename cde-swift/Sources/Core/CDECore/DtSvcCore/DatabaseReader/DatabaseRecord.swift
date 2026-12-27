import Foundation

/// One `ACTION name { … }`, `DATA_CRITERIA name { … }` or
/// `DATA_ATTRIBUTES name { … }`, with variables already replaced.
public struct DatabaseRecord: Equatable, Sendable {
    public var kind: String
    public var name: String
    public var fields: [DatabaseField]
    public var file: String
    public var line: Int

    public subscript(_ name: String) -> String? { fields.first { $0.name == name }?.value }
}
