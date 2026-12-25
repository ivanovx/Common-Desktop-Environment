import CX11
import Foundation
import WMToolSupport

// wmstress: smoke and stress test for the Swift dtwm/mwm.
//   DISPLAY=:5 wmstress [windows] [rounds]
//
// Each round maps N top-level windows that take WM_DELETE_WINDOW, measures
// how long the window manager takes to reparent and map them, asks it to
// close each one with _NET_CLOSE_WINDOW (the path of the frame X button),
// destroys each window when the WM forwards WM_DELETE_WINDOW, and checks
// that the WM still owns WM_S<n>. Before closing it resizes one window with
// _NET_MOVERESIZE_WINDOW in a tight loop (WMSTRESS_NO_RESIZE=1 skips it).
// Exit status 0 when every check passed.

let args = CommandLine.arguments
let count = min(64, max(1, args.count > 1 ? Int(args[1]) ?? 6 : 6))
let rounds = args.count > 2 ? Int(args[2]) ?? 3 : 3

let display = openDisplay("wmstress")
ignoreXErrors()
let checks = Checks()
let wmProtocols = display.atom("WM_PROTOCOLS")
let wmDelete = display.atom("WM_DELETE_WINDOW")
let netClose = display.atom("_NET_CLOSE_WINDOW")
let netMoveResize = display.atom("_NET_MOVERESIZE_WINDOW")

func wmOwner() -> Window {
    XGetSelectionOwner(display, display.atom("WM_S\(display.screen)"))
}

/// Waits for an event of this type (on this window, if not 0).
func waitEvent(_ type: Int32, _ window: Window, timeout: Double) -> XEvent? {
    let deadline = nowMs() + timeout
    while nowMs() < deadline {
        while XPending(display) > 0 {
            var event = XEvent()
            XNextEvent(display, &event)
            if event.type == type && (window == 0 || event.xany.window == window) { return event }
        }
        sleepMs(1)
    }
    return nil
}

func makeWindow(_ index: Int) -> Window {
    let screen = display.screen
    let window = XCreateSimpleWindow(display, display.root, Int32(40 + index * 30), Int32(40 + index * 30),
                                     420, 280, 0, XBlackPixel(display, screen), XWhitePixel(display, screen))
    XStoreName(display, window, "wmstress window \(index)")
    var protocols = [wmDelete]
    XSetWMProtocols(display, window, &protocols, 1)
    XSelectInput(display, window, StructureNotifyMask | ExposureMask)
    return window
}

let owner = wmOwner()
checks.check(owner != 0, "window manager owns WM_S selection at start")

for round in 0..<rounds {
    let started = nowMs()
    let windows = (0..<count).map { i -> Window in
        let w = makeWindow(i)
        XMapWindow(display, w)
        return w
    }
    XFlush(display)
    var mapped = 0
    var worst = 0.0
    for window in windows {
        let before = nowMs()
        if waitEvent(MapNotify, window, timeout: 3000) != nil { mapped += 1 }
        worst = max(worst, nowMs() - before)
    }
    print(String(format: "round %d: mapped %d/%d windows in %.1f ms (slowest wait %.1f ms)",
                 round, mapped, count, nowMs() - started, worst))
    checks.check(mapped == count, "every window was mapped by the WM")

    let resizeStarted = nowMs()
    let steps = ProcessInfo.processInfo.environment["WMSTRESS_NO_RESIZE"] == nil ? 200 : 0
    for step in 0..<steps {
        let flags = (1 << 10) | (1 << 11) | 1      // width, height, NorthWest gravity
        display.sendRootMessage(windows[0], netMoveResize,
                                [flags, 0, 0, 300 + (step % 50) * 8, 200 + (step % 50) * 4])
    }
    XSync(display, 0)
    print(String(format: "round %d: queued 200 resize requests in %.1f ms", round, nowMs() - resizeStarted))

    let closeStarted = nowMs()
    for window in windows { display.sendRootMessage(window, netClose, [0, 2]) }
    var closed = 0
    let deadline = nowMs() + 5000
    while closed < count && nowMs() < deadline {
        guard var event = waitEvent(ClientMessage, 0, timeout: 200) else { continue }
        let first = withUnsafeBytes(of: &event.xclient.data.l) { $0.load(as: Int.self) }
        if event.xclient.message_type == wmProtocols && Atom(UInt(bitPattern: first)) == wmDelete {
            XDestroyWindow(display, event.xclient.window)
            XFlush(display)
            closed += 1
        }
    }
    print(String(format: "round %d: WM delivered %d/%d WM_DELETE_WINDOW in %.1f ms",
                 round, closed, count, nowMs() - closeStarted))
    checks.check(closed == count, "every close request reached its client")
    XSync(display, 0)
    sleepMs(300)
    checks.check(wmOwner() == owner && owner != 0, "window manager still alive after closing windows")
}
print("X errors seen by the test client: \(xErrors)")
XCloseDisplay(display)
checks.finish()
