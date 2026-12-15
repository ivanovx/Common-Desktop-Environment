import CX11
import Foundation
#if canImport(Glibc)
import Glibc
#endif

/// Swift equivalent of XtAppNextEvent/XtDispatchEvent for this WM's
/// non-widget Xlib windows. WindowManager's dispatcher routes each event to
/// menu, workspace, client, and feedback-window handlers.
final class X11EventLoop {
    private let display: OpaquePointer
    private let dispatch: (XEvent) -> Void
    private let sessionFileDescriptor: Int32?
    private let processSessionMessages: () -> Void

    init(display: OpaquePointer, sessionFileDescriptor: Int32? = nil,
         dispatch: @escaping (XEvent) -> Void,
         processSessionMessages: @escaping () -> Void = {}) {
        self.display = display
        self.dispatch = dispatch
        self.sessionFileDescriptor = sessionFileDescriptor
        self.processSessionMessages = processSessionMessages
    }

    func run(while shouldContinue: () -> Bool, onTimer: () -> Void = {}) {
        var nextTimer = Date().addingTimeInterval(1)
        while shouldContinue() {
            if XPending(display) == 0 {
                var descriptors = [pollfd(
                    fd: XConnectionNumber(display), events: Int16(POLLIN), revents: 0
                )]
                if let sessionFileDescriptor {
                    descriptors.append(pollfd(
                        fd: sessionFileDescriptor, events: Int16(POLLIN), revents: 0
                    ))
                }
                _ = poll(&descriptors, nfds_t(descriptors.count), 100)
                if descriptors.count > 1, descriptors[1].revents & Int16(POLLIN) != 0 {
                    processSessionMessages()
                }
            }
            while XPending(display) > 0 {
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
