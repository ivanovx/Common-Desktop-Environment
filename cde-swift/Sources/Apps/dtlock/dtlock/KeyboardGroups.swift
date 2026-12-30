import CX11
import MotifX11

/// The layouts of the keyboard. The window manager, whose keys change them,
/// hears nothing while the screen is locked, and a password that was made
/// with one layout cannot be typed with another.
final class KeyboardGroups {
    private static let coreKeyboard: UInt32 = 0x0100
    private static let groupState: UInt = 1 << 4
    private static let stateNotify: UInt32 = 2

    private let display: OpaquePointer
    private let eventBase: Int32
    let names: [String]

    init?(_ display: OpaquePointer) {
        var opcode: Int32 = 0, event: Int32 = 0, error: Int32 = 0, major: Int32 = 1, minor: Int32 = 0
        guard XkbQueryExtension(display, &opcode, &event, &error, &major, &minor) != 0 else { return nil }
        self.display = display
        eventBase = event
        names = Self.names(rules: XkbRules.names(display: display, root: XDefaultRootWindow(display)))
        _ = XkbSelectEventDetails(display, Self.coreKeyboard, Self.stateNotify, Self.groupState, Self.groupState)
    }

    /// "us,bg" is the third field of the rules.
    static func names(rules: [String]) -> [String] {
        guard rules.count > 2 else { return [] }
        return rules[2].split(separator: ",").prefix(4).map { $0.uppercased() }
    }

    var current: Int {
        get {
            var state = XkbStateRec()
            return XkbGetState(display, Self.coreKeyboard, &state) == 0 ? Int(state.group) : 0
        }
        set {
            _ = XkbLockGroup(display, Self.coreKeyboard, UInt32(newValue))
            XFlush(display)
        }
    }

    func isChange(_ event: XEvent) -> Bool { event.type == eventBase }
}
