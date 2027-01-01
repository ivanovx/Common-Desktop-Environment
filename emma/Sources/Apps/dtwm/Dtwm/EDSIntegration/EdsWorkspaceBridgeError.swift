enum EdsWorkspaceBridgeError: Error, CustomStringConvertible {
    case windowCreationFailed

    var description: String {
        switch self {
        case .windowCreationFailed:
            return "cannot create EDS workspace protocol window"
        }
    }
}
