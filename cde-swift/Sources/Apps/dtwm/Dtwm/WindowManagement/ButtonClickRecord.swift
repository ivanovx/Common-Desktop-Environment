import CX11
import DtwmCore

struct ButtonClickRecord {
    let button: Int
    let modifiers: UInt32
    let window: Window
    let context: MwmContext
    let client: Window?
    let time: Time
}
