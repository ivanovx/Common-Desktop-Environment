// Keyboard, beep and mouse. The server gets every change at once, so the user
// can try it; Cancel gives the old settings back.

import CX11
import MotifTheme

func keyboardState(_ display: OpaquePointer) -> XKeyboardState {
    var state = XKeyboardState()
    XGetKeyboardControl(display, &state)
    return state
}
