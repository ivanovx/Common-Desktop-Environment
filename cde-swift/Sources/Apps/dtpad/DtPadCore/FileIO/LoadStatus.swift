/// Кодовете за грешка на `DtEditor*` функциите, използвани във fileIo.c, със съобщенията
/// от каталога dtpad.msg (set 6).
public enum LoadStatus: Equatable, Sendable {
    case ok
    case readOnlyFile
    case nonexistentFile
    case directory
    case charSpecialFile
    case blockModeFile
    case nullsRemoved
    case insufficientMemory
    case noFileAccess
    case unreadableFile
    case unknown

    /// Заредено ли е съдържанието (fileLoaded в LoadFile).
    public var loaded: Bool { self == .ok || self == .readOnlyFile || self == .nullsRemoved }

    public var message: String? {
        switch self {
        case .ok: return nil
        case .readOnlyFile: return "This file has been opened for reading only."
        case .nonexistentFile: return "This file does not exist."
        case .directory: return "Unable to edit a Directory."
        case .charSpecialFile: return "Unable to edit a character special device file."
        case .blockModeFile: return "Unable to edit a block mode device file."
        case .nullsRemoved: return "Embedded Nulls stripped from file."
        case .insufficientMemory: return "Unable to load file (insufficient memory)."
        case .noFileAccess: return "Unable to access file (can't determine its status)."
        case .unreadableFile: return "Unable to read from the file (probably no read permission)."
        case .unknown: return "Unable to read from the file (unknown reason)."
        }
    }
}
