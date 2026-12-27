public enum FpError: Error, CustomStringConvertible {
    case noPanelDefined
    public var description: String {
        switch self {
        case .noPanelDefined: return "Не е намерен нито един PANEL запис в .fp файловете"
        }
    }
}
