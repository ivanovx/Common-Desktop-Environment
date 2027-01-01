import Foundation

public struct FileEntry: Hashable, Sendable {
    public var name: String
    public var path: String
    public var type: LogicalType
    public var isDirectory: Bool
    public var isSymlink: Bool
    public var linkTarget: String?
    public var size: UInt64
    public var modified: Date
    public var mode: UInt16          // st_mode & 07777
    public var owner: String
    public var group: String

    public var isDotEntry: Bool { name.hasPrefix(".") }
}
