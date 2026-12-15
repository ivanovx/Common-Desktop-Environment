import CX11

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

    func run(while shouldContinue: () -> Bool) {
        while shouldContinue() {
            var event = XEvent()
            XNextEvent(display, &event)
            dispatch(event)
        }
    }
}
