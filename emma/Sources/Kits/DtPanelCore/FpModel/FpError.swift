public enum FpError: Error, CustomStringConvertible {
    case noPanelDefined
    public var description: String {
        switch self {
        case .noPanelDefined: return "No PANEL record was found in the .fp files"
        }
    }
}
