import Foundation

public enum SaveStatus: Equatable, Sendable {
    case ok
    case needsFileName
    case fileExists
    case directory
    case noPermission
    case noSuchDirectory
    case noSpace
    case readOnlyFilesystem
    case other(Int32)

    public var message: String? {
        switch self {
        case .ok: return nil
        case .needsFileName: return "No file name is associated with the text."
        case .fileExists: return "The file already exists."
        case .directory: return "Unable to write: the name is a directory."
        case .noPermission: return "Unable to write the file (no write permission)."
        case .noSuchDirectory: return "Unable to write the file (the directory does not exist)."
        case .noSpace: return "Unable to write the file (no space left on device)."
        case .readOnlyFilesystem: return "Unable to write the file (read-only file system)."
        case .other(let e): return "Unable to write the file (\(String(cString: strerror(e))))."
        }
    }
}
