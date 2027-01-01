import CX11
#if canImport(Glibc)
import Glibc
#endif

/// Swift equivalent of XtAppNextEvent/XtDispatchEvent for non-widget Xlib
/// windows.
///
/// Each iteration has three phases:
/// 1. dispatch: drain events already read from the socket, collapsing runs
///    of MotionNotify for the same window into the newest one (a 1000 Hz
///    mouse would otherwise trigger one move/resize per hardware sample).
///    Requests produced while dispatching are *not* flushed per event;
///    XPending() would flush the output buffer on every call and turn one
///    batch into hundreds of small writes. ConfigureNotify runs for the same
///    window are collapsed the same way: a window manager resize produces
///    one per step, and only the last size needs a layout;
/// 2. commit: `onBatchEnd` and the RepaintQueue repaint invalidated widgets,
///    publish coalesced properties and flush the connection once;
/// 3. wait: poll() on the X connection, extra descriptors (XSMP) and the
///    worker mailbox until the next timer deadline. Nothing wakes an idle
///    client.
public final class X11EventLoop {
    /// An additional descriptor serviced by the loop. `service` returns
    /// false when the descriptor is dead and must no longer be polled.
    public struct Source {
        public let fileDescriptor: Int32
        /// Something waits to be written: `service` is wanted for that too.
        public let wantsOutput: () -> Bool
        public let service: () -> Bool

        public init(fileDescriptor: Int32, wantsOutput: @escaping () -> Bool = { false }, service: @escaping () -> Bool) {
            self.fileDescriptor = fileDescriptor
            self.wantsOutput = wantsOutput
            self.service = service
        }
    }

    private enum QueueMode {
        static let alreadyQueued: Int32 = 0
        static let afterReading: Int32 = 1
    }

    private let maximumEventsPerBatch = 256
    private let display: OpaquePointer
    private let dispatch: (inout XEvent) -> Void
    private var sources: [Source]
    private let scheduler: TimerScheduler
    private let mailbox: MainThreadMailbox
    /// Reused by every wait(): an idle-wake must not allocate.
    private var descriptors: ContiguousArray<pollfd> = []

    public init(display: OpaquePointer, sources: [Source] = [],
                scheduler: TimerScheduler, mailbox: MainThreadMailbox,
                dispatch: @escaping (inout XEvent) -> Void) {
        self.display = display
        self.dispatch = dispatch
        self.sources = sources
        self.scheduler = scheduler
        self.mailbox = mailbox
    }

    /// Adds a descriptor, also while the loop runs. X thread only.
    public func add(_ source: Source) { sources.append(source) }

    /// Call before closing the descriptor: its number may come back for
    /// another file. X thread only.
    public func remove(fileDescriptor: Int32) { sources.removeAll { $0.fileDescriptor == fileDescriptor } }

    public func run(while shouldContinue: () -> Bool, onBatchEnd: () -> Void = {}) {
        RepaintQueue.begin()
        defer { RepaintQueue.end() }
        while shouldContinue() {
            var handledEvents = 0
            // Read whatever the server already sent, without flushing.
            while handledEvents < maximumEventsPerBatch
                    && XEventsQueued(display, QueueMode.afterReading) > 0 {
                var event = XEvent()
                XNextEvent(display, &event)
                if event.type == XEventKind.motionNotify {
                    collapseMotion(into: &event)
                } else if event.type == XEventKind.configureNotify {
                    collapseConfigure(into: &event)
                }
                dispatch(&event)
                handledEvents += 1
            }
            if handledEvents == maximumEventsPerBatch {
                // Under an event flood wait() is skipped; keep worker
                // results flowing anyway.
                mailbox.drain()
            }
            scheduler.fireDue()
            onBatchEnd()
            RepaintQueue.flush()
            guard shouldContinue() else { break }
            // XPending flushes once per batch and reports events that
            // arrived while committing.
            if XPending(display) == 0, RepaintQueue.isEmpty { wait() }
        }
    }

    /// Replace `event` by later MotionNotify events for the same window as
    /// long as they are next in the queue. Event order is preserved: any
    /// other event type stops the merge.
    private func collapseMotion(into event: inout XEvent) {
        while XEventsQueued(display, QueueMode.afterReading) > 0 {
            var next = XEvent()
            XPeekEvent(display, &next)
            guard next.type == XEventKind.motionNotify, next.xmotion.window == event.xmotion.window else { return }
            XNextEvent(display, &event)
        }
    }

    /// Replace `event` by later ConfigureNotify events of the same window
    /// that are next in the queue; the last one carries the final geometry.
    private func collapseConfigure(into event: inout XEvent) {
        while XEventsQueued(display, QueueMode.alreadyQueued) > 0 {
            var next = XEvent()
            XPeekEvent(display, &next)
            guard next.type == XEventKind.configureNotify, next.xconfigure.window == event.xconfigure.window,
                  next.xconfigure.event == event.xconfigure.event else { return }
            XNextEvent(display, &event)
        }
    }

    private func wait() {
        descriptors.removeAll(keepingCapacity: true)
        descriptors.append(pollfd(fd: XConnectionNumber(display), events: Int16(POLLIN), revents: 0))
        let mailboxIndex: Int?
        if let descriptor = mailbox.fileDescriptor {
            mailboxIndex = descriptors.count
            descriptors.append(pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0))
        } else {
            mailboxIndex = nil
        }
        let firstSource = descriptors.count
        let polled = sources
        for source in polled {
            let events = source.wantsOutput() ? POLLIN | POLLOUT : POLLIN
            descriptors.append(pollfd(fd: source.fileDescriptor, events: Int16(events), revents: 0))
        }
        let timeout = scheduler.pollTimeout()
        let ready = descriptors.withUnsafeMutableBufferPointer {
            poll($0.baseAddress, nfds_t($0.count), timeout)
        }
        guard ready > 0 else { return }
        if let mailboxIndex, descriptors[mailboxIndex].revents != 0 {
            mailbox.drain()
        }
        let readyMask = Int16(POLLIN | POLLOUT | POLLERR | POLLHUP | POLLNVAL)
        var dead: [Int32] = []
        for (offset, source) in polled.enumerated() where descriptors[firstSource + offset].revents & readyMask != 0 {
            // A closure of the mailbox or of another source may have removed it.
            guard sources.contains(where: { $0.fileDescriptor == source.fileDescriptor }) else { continue }
            // A dead connection reports HUP forever: drop it as soon as its
            // owner reports EOF, or the loop would spin.
            if !source.service() { dead.append(source.fileDescriptor) }
        }
        if !dead.isEmpty { sources.removeAll { dead.contains($0.fileDescriptor) } }
    }
}
