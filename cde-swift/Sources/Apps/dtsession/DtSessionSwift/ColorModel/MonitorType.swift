import CX11

enum MonitorType: Int32 {
    case blackWhite = 0, lowColor, mediumColor, highColor
    /// The "DEFAULT" resource value, resolved by the number of planes.
    static let unset: Int32 = 4
}
