import CX11
import MotifGraphics
import MotifX11
import DtwmCore

/// Transient pointer interaction records owned by WindowManager.
struct DragOperation {
    enum Mode {
        case move
        case resize(ResizeEdges)
    }

    let client: Window
    var mode: Mode
    var startRootX: Int
    var startRootY: Int
    let origin: FrameRect
    var initial: FrameRect
    var latest: FrameRect
    var interactivePlacement = false
}

struct PendingButtonAction {
    let button: Int
    let modifiers: UInt32
    let window: Window
    let context: MwmContext
    let client: Window?
    let requiresUngrab: Bool
    let rootX: Int
    let rootY: Int
}

struct ButtonClickRecord {
    let button: Int
    let modifiers: UInt32
    let window: Window
    let context: MwmContext
    let client: Window?
    let time: Time
}
