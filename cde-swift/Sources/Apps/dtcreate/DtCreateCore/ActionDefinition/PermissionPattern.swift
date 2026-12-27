import Foundation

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
