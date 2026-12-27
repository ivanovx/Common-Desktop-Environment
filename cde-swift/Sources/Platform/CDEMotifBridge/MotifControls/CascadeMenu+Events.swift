import CX11
import MotifX11

public extension CascadeMenu {
    /// Pointer and keys while the menu holds the grab: nil for the events it
    /// does not take, else what they did and their time.
    func handle(_ event: inout XEvent) -> (outcome: Outcome, time: Time)? {
        switch event.type {
        case XEventKind.motionNotify:
            pointerMoved(rootX: Int(event.xmotion.x_root), rootY: Int(event.xmotion.y_root))
            return (.none, event.xmotion.time)
        case XEventKind.buttonPress:
            return (buttonPressed(rootX: Int(event.xbutton.x_root), rootY: Int(event.xbutton.y_root)), event.xbutton.time)
        case XEventKind.buttonRelease:
            return (buttonReleased(rootX: Int(event.xbutton.x_root), rootY: Int(event.xbutton.y_root)), event.xbutton.time)
        case XEventKind.keyPress:
            let key: Key
            switch XKeycodeToKeysym(event.xkey.display, KeyCode(truncatingIfNeeded: event.xkey.keycode), 0) {
            case XStringToKeysym("Up"): key = .up
            case XStringToKeysym("Down"): key = .down
            case XStringToKeysym("Left"): key = .left
            case XStringToKeysym("Right"): key = .right
            case XStringToKeysym("Return"), XStringToKeysym("KP_Enter"), XStringToKeysym("space"): key = .activate
            case XStringToKeysym("Escape"): key = .escape
            default: return (.none, event.xkey.time)
            }
            return (self.key(key), event.xkey.time)
        default:
            return nil
        }
    }
}
