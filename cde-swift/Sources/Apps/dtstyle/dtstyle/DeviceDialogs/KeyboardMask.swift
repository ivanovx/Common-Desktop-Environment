import CX11

// XChangeKeyboardControl
enum KeyboardMask {
    static let click: UInt = 1 << 0, bellPercent: UInt = 1 << 1, bellPitch: UInt = 1 << 2, bellDuration: UInt = 1 << 3, autoRepeat: UInt = 1 << 7
}
