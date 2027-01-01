import CX11

/// What dtstyle has changed during the session (C smCust); set by the
/// messages that announce the _DT_SM_*_INFO properties.
struct CustomizedSettings: OptionSet {
    let rawValue: Int
    static let pointer = CustomizedSettings(rawValue: 1 << 0)
    static let screenSaver = CustomizedSettings(rawValue: 1 << 1)
    static let audio = CustomizedSettings(rawValue: 1 << 2)
    static let keyboard = CustomizedSettings(rawValue: 1 << 3)
    static let font = CustomizedSettings(rawValue: 1 << 4)
    static let preedit = CustomizedSettings(rawValue: 1 << 5)
    static let doubleClick = CustomizedSettings(rawValue: 1 << 6)
}
