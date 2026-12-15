import CX11
import Foundation

/// Swift equivalent of XtAppNextEvent/XtDispatchEvent for this WM's
/// non-widget Xlib windows. WindowManager's dispatcher routes each event to
/// menu, workspace, client, and feedback-window handlers.
final class X11EventLoop {
    private let display: OpaquePointer
    private let dispatch: (XEvent) -> Void

    init(display: OpaquePointer, dispatch: @escaping (XEvent) -> Void) {
        self.display = display
        self.dispatch = dispatch
    }

    func run(while shouldContinue: () -> Bool, onTimer: () -> Void = {}) {
        var nextTimer = Date().addingTimeInterval(1)
        while shouldContinue() {
            if XPending(display) == 0 {
                Thread.sleep(forTimeInterval: 0.1)
            }
            if XPending(display) > 0 {
                var event = XEvent()
                XNextEvent(display, &event)
                dispatch(event)
            }
            if Date() >= nextTimer {
                onTimer()
                nextTimer = Date().addingTimeInterval(1)
            }
        }
    }
}
