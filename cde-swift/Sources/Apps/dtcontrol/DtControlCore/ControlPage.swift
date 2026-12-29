/// The pages of the Control Panel, in the order of its side bar.
public enum ControlPage: String, CaseIterable, Sendable {
    case appearance, fonts, cursors, region, keyboard, mouse, sound, display, datetime, network, bluetooth, power, panel, startup, about

    public var title: String {
        switch self {
        case .appearance: "Appearance"
        case .fonts: "Fonts"
        case .cursors: "Cursors"
        case .region: "Region"
        case .keyboard: "Keyboard"
        case .mouse: "Mouse"
        case .sound: "Sound"
        case .display: "Display"
        case .datetime: "Date & Time"
        case .network: "Network"
        case .bluetooth: "Bluetooth"
        case .power: "Power"
        case .panel: "Panel"
        case .startup: "Startup"
        case .about: "About"
        }
    }

    /// Icon names, the first one found wins (assets/icons, then the CDE ones).
    public var icon: String {
        switch self {
        case .appearance: "preferences-desktop-theme|DtColor"
        case .fonts: "preferences-desktop-font|DtFont"
        case .cursors: "tool-pointer|DtMouse"
        case .region: "preferences-desktop-locale"
        case .keyboard: "input-keyboard|preferences-desktop-keyboard|DtKeybd"
        case .mouse: "input-mouse|DtMouse"
        case .sound: "multimedia-volume-control|DtBeep"
        case .display: "video-display|preferences-desktop-display|DtScrn"
        case .datetime: "preferences-system-time|DtCMday"
        case .network: "network-wireless"
        case .bluetooth: "bluetooth"
        case .power: "preferences-system-power|battery"
        case .panel: "preferences-desktop|DtDtwm"
        case .startup: "preferences-system|DtStart"
        case .about: "computer|help-about"
        }
    }

    /// The page a request names: its id or its title, any case; nil for
    /// an unknown one.
    public init?(name: String) {
        let key = name.lowercased().filter { $0.isLetter }
        guard let page = Self.allCases.first(where: { $0.rawValue == key || $0.title.lowercased().filter(\.isLetter) == key })
        else { return nil }
        self = page
    }
}
