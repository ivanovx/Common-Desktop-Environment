enum CdeWorkspaceBridgeError: Error, CustomStringConvertible {
    case windowCreationFailed

    var description: String {
        switch self {
        case .windowCreationFailed:
            return "cannot create CDE workspace protocol window"
        }
    }
}
