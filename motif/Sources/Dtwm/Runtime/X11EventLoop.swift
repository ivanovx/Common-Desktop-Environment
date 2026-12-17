import CX11
import Foundation
#if canImport(Glibc)
import Glibc
#endif

/// Swift equivalent of XtAppNextEvent/XtDispatchEvent for this WM's
/// non-widget Xlib windows. WindowManager's dispatcher routes each event to
/// menu, workspace, client, and feedback-window handlers.
final class X11EventLoop {
    private let maximumEventsPerBatch = 128
    private let display: OpaquePointer
    private let dispatch: (XEvent) -> Void
    private var sessionFileDescriptor: Int32?
    private let processSessionMessages: () -> Bool

    init(display: OpaquePointer, sessionFileDescriptor: Int32? = nil,
         dispatch: @escaping (XEvent) -> Void,
         processSessionMessages: @escaping () -> Bool = { true }) {
        self.display = display
        self.dispatch = dispatch
        self.sessionFileDescriptor = sessionFileDescriptor
        self.processSessionMessages = processSessionMessages
    }

    func run(while shouldContinue: () -> Bool, nextDeadline: () -> Date? = { nil },
             onDeadline: () -> Void = {}, onTimer: () -> Void = {}) {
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
                let auxiliaryDeadline = nextDeadline()
                let wakeup = min(nextTimer, auxiliaryDeadline ?? nextTimer)
                let timerDelay = max(0, wakeup.timeIntervalSinceNow)
                let timerMilliseconds = min(1_000.0, (timerDelay * 1_000).rounded(.up))
                let pollTimeout = Int32(timerMilliseconds)
                _ = poll(&descriptors, nfds_t(descriptors.count), pollTimeout)
                if descriptors.count > 1,
                   descriptors[1].revents & Int16(POLLIN | POLLERR | POLLHUP | POLLNVAL) != 0 {
                    // A dead XSMP connection reports HUP forever. Remove its
                    // descriptor from poll as soon as libICE reports EOF, or
                    // the WM can spin and starve X events and its panel timer.
                    if !processSessionMessages() { sessionFileDescriptor = nil }
                }
            }
            var handledEvents = 0
            while handledEvents < maximumEventsPerBatch && XPending(display) > 0 {
                var event = XEvent()
                XNextEvent(display, &event)
                dispatch(event)
                handledEvents += 1
            }
            if let deadline = nextDeadline(), Date() >= deadline {
                onDeadline()
            }
            if Date() >= nextTimer {
                onTimer()
                nextTimer = Date().addingTimeInterval(1)
            }
        }
    }
}
