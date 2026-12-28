/// Where the .desktop files are and which ones: two equal values mean that
/// the catalog would read the same.
public struct DesktopApplicationFolders: Equatable, Sendable {
    /// The state of a file or folder on the disk.
    struct Stamp: Equatable, Sendable {
        var seconds: Int
        var nanoseconds: Int
        var size: Int
        var file: UInt64
    }

    /// The folders in which a change can add, change or remove an
    /// application. For one that does not exist its nearest parent, where it
    /// may appear.
    public internal(set) var watched: [String] = []
    var stamps: [String: Stamp] = [:]
}
