import CX11
import DtPanelCore
import Foundation

// Числените стойности са от <X11/X.h> (протоколни константи). Дефинирани са тук,
// защото Swift не импортира всички C макроси надеждно.
enum XConst {
    static let buttonPress: Int32 = 4
    static let buttonRelease: Int32 = 5
    static let motionNotify: Int32 = 6
    static let leaveNotify: Int32 = 8
    static let expose: Int32 = 12
    static let mapNotify: Int32 = 19
    static let configureNotify: Int32 = 22
    static let propertyNotify: Int32 = 28
    static let clientMessage: Int32 = 33

    static let buttonPressMask = 1 << 2
    static let buttonReleaseMask = 1 << 3
    static let enterWindowMask = 1 << 4
    static let leaveWindowMask = 1 << 5
    static let pointerMotionMask = 1 << 6
    static let exposureMask = 1 << 15
    static let structureNotifyMask = 1 << 17
    static let substructureNotifyMask = 1 << 19
    static let substructureRedirectMask = 1 << 20
    static let propertyChangeMask = 1 << 22

    static let cwOverrideRedirect: UInt = 1 << 9

    static let propModeReplace: Int32 = 0
    static let zPixmap: Int32 = 2
    static let convex: Int32 = 2
    static let coordModeOrigin: Int32 = 0
    static let grabModeAsync: Int32 = 1

    static let xaAtom: Atom = 4
    static let xaCardinal: Atom = 6
    static let xaString: Atom = 31
}

/// Малък помощник за 0xRRGGBB цветове.
struct RGB: Hashable {
    var value: UInt32
    init(_ v: UInt32) { value = v }
    var r: Int { Int((value >> 16) & 0xFF) }
    var g: Int { Int((value >> 8) & 0xFF) }
    var b: Int { Int(value & 0xFF) }

    func scaled(_ f: Double) -> RGB {
        func c(_ v: Int) -> UInt32 { UInt32(max(0, min(255, Int(Double(v) * f)))) }
        return RGB(c(r) << 16 | c(g) << 8 | c(b))
    }
    var lighter: RGB { scaled(1.35) }
    var darker: RGB { scaled(0.55) }
}

/// Неутрална сива палитра с CDE зелено за Launch.
enum Palette {
    static let background = RGB(0x245EDC)
    static let activeWorkspace = RGB(0x7D8580)
    static let launch = RGB(0x3E9B27)
    static let text = RGB(0xFFFFFF)
    static let barTop = RGB(0x3168D5)
    static let barBottom = RGB(0x1941A5)
    static let taskTop = RGB(0x3C78E6)
    static let taskBottom = RGB(0x2B5FC7)
    static let taskActiveTop = RGB(0x183C8C)
    static let taskActiveBottom = RGB(0x214FA8)
    static let trayTop = RGB(0x1290E8)
    static let trayBottom = RGB(0x0E73C2)
    static let clockFace = RGB(0xE7E7E7)
    static let busyIdle = RGB(0x3C9A50)
    static let busyActive = RGB(0xE0A020)
    static let mailAlert = RGB(0xD04040)
}
