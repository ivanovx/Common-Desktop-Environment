import CX11
import DtwmCore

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
