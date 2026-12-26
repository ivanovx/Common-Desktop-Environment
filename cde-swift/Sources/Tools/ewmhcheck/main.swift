import CX11
import CXext
import Foundation
import WMToolSupport

// ewmhcheck: protocol conformance checks for dtwm against a live X server.
//   DISPLAY=:7 ewmhcheck      (with dtwm already running)
//
// Covers the ICCCM/EWMH behaviour the Swift WM implements beyond basic
// management: the supporting-WM check window, window types, fullscreen,
// sticky, _NET_MOVERESIZE_WINDOW, synthetic ConfigureNotify for no-op
// requests, SHAPE frames, the sync-request counter setup and the initial
// _NET_WM_STATE.

let dpy = openDisplay("ewmhcheck")
let root = dpy.root
let checks = Checks()
func A(_ name: String) -> Atom { dpy.atom(name) }

func create(_ w: UInt32, _ h: UInt32, type: String? = nil) -> Window {
    var attributes = XSetWindowAttributes()
    attributes.event_mask = StructureNotifyMask | PropertyChangeMask
    let win = XCreateWindow(dpy, root, 40, 40, w, h, 0, 0, UInt32(InputOutput), nil,
                            UInt(CWEventMask), &attributes)
    XStoreName(dpy, win, "ewmhcheck")
    if let type { dpy.setLongs(win, A("_NET_WM_WINDOW_TYPE"), XA_ATOM, [Int(A(type))]) }
    return win
}

/// Maps the window and waits until the WM has reparented it.
func mapAndWait(_ win: Window) -> Bool {
    XMapWindow(dpy, win)
    XFlush(dpy)
    for _ in 0..<200 {
        var attributes = XWindowAttributes()
        if XGetWindowAttributes(dpy, win, &attributes) != 0 && attributes.map_state == IsViewable,
           let parent = dpy.parent(of: win), parent != root {
            return true
        }
        sleepMs(10)
    }
    return false
}

func geometry(_ win: Window) -> (x: Int32, y: Int32, w: UInt32, h: UInt32) {
    var r: Window = 0, child: Window = 0
    var lx: Int32 = 0, ly: Int32 = 0, x: Int32 = 0, y: Int32 = 0
    var w: UInt32 = 0, h: UInt32 = 0, bw: UInt32 = 0, depth: UInt32 = 0
    XGetGeometry(dpy, win, &r, &lx, &ly, &w, &h, &bw, &depth)
    XTranslateCoordinates(dpy, win, root, 0, 0, &x, &y, &child)
    return (x, y, w, h)
}

func settle() {
    XSync(dpy, 0)
    sleepMs(150)
    XSync(dpy, 0)
}

func message(_ win: Window, _ type: String, _ l: Int...) { dpy.sendRootMessage(win, A(type), l) }

func extents(_ win: Window) -> [Int]? {
    dpy.longs(win, A("_NET_FRAME_EXTENTS"), XA_CARDINAL).flatMap { $0.count == 4 ? $0 : nil }
}

func testSupportingWindow() {
    let v = dpy.longs(root, A("_NET_SUPPORTING_WM_CHECK"), XA_WINDOW)
    let check = v?.count == 1 ? Window(UInt(bitPattern: v![0])) : 0
    checks.check(check != 0 && check != root, "_NET_SUPPORTING_WM_CHECK names a child window (0x\(String(check, radix: 16)))")
    guard check != 0 else { return }
    let own = dpy.longs(check, A("_NET_SUPPORTING_WM_CHECK"), XA_WINDOW)
    checks.check(own?.count == 1 && Window(UInt(bitPattern: own![0])) == check, "check window points to itself")
    var type: Atom = 0
    var format: Int32 = 0
    var items: UInt = 0, after: UInt = 0
    var data: UnsafeMutablePointer<UInt8>?
    XGetWindowProperty(dpy, check, A("_NET_WM_NAME"), 0, 64, 0, A("UTF8_STRING"), &type, &format, &items, &after, &data)
    let name = data.map { String(decoding: UnsafeBufferPointer(start: $0, count: Int(items)), as: UTF8.self) } ?? ""
    if let data { XFree(data) }
    checks.check(items > 0, "check window has _NET_WM_NAME \"\(name)\"")
    checks.check(dpy.has(root, A("_NET_SUPPORTED"), A("_NET_WM_MOVERESIZE")), "_NET_SUPPORTED lists _NET_WM_MOVERESIZE")
    checks.check(dpy.has(root, A("_NET_SUPPORTED"), A("_NET_WM_STATE_STICKY")), "_NET_SUPPORTED lists _NET_WM_STATE_STICKY")
    let g = dpy.longs(root, A("_NET_DESKTOP_GEOMETRY"), XA_CARDINAL) ?? []
    checks.check(g.count == 2 && g[0] == Int(XDisplayWidth(dpy, 0)),
                 "_NET_DESKTOP_GEOMETRY = \(g.first ?? 0)x\(g.count > 1 ? g[1] : 0)")
}

func testTypes() {
    let splash = create(200, 120, type: "_NET_WM_WINDOW_TYPE_SPLASH")
    checks.check(mapAndWait(splash), "splash window managed")
    settle()
    let e = extents(splash)
    checks.check(e != nil && e![0] == 0 && e![2] == 0,
                 "splash is undecorated (frame extents \((e ?? [-1, -1, -1, -1]).map(String.init).joined(separator: ",")))")
    XDestroyWindow(dpy, splash)

    let dialog = create(200, 120, type: "_NET_WM_WINDOW_TYPE_DIALOG")
    checks.check(mapAndWait(dialog), "dialog window managed")
    settle()
    checks.check(!dpy.has(dialog, A("_NET_WM_ALLOWED_ACTIONS"), A("_NET_WM_ACTION_MINIMIZE")), "dialog cannot be minimized")
    let d = extents(dialog)
    checks.check(d != nil && d![2] > 0, "dialog has a title bar (top extent \(d?[2] ?? -1))")
    XDestroyWindow(dpy, dialog)
    settle()
}

func testFullscreen(_ win: Window) {
    let before = geometry(win)
    message(win, "_NET_WM_STATE", 1, Int(A("_NET_WM_STATE_FULLSCREEN")), 0, 1, 0)
    settle()
    let full = geometry(win)
    checks.check(full.x == 0 && full.y == 0 && Int32(full.w) == dpy.width && Int32(full.h) == dpy.height,
                 "fullscreen covers the screen without frame (\(full.x),\(full.y) \(full.w)x\(full.h))")
    checks.check(dpy.has(win, A("_NET_WM_STATE"), A("_NET_WM_STATE_FULLSCREEN")), "_NET_WM_STATE has FULLSCREEN")
    message(win, "_NET_WM_STATE", 0, Int(A("_NET_WM_STATE_FULLSCREEN")), 0, 1, 0)
    settle()
    let back = geometry(win)
    checks.check(back.w == before.w && back.h == before.h && back.x == before.x && back.y == before.y,
                 "leaving fullscreen restores \(before.w)x\(before.h)+\(before.x)+\(before.y) "
                 + "(got \(back.w)x\(back.h)+\(back.x)+\(back.y))")
}

func testSticky(_ win: Window) {
    let all = 0xFFFF_FFFF
    message(win, "_NET_WM_STATE", 1, Int(A("_NET_WM_STATE_STICKY")), 0, 1, 0)
    settle()
    var d = dpy.longs(win, A("_NET_WM_DESKTOP"), XA_CARDINAL)
    checks.check(d?.count == 1 && d![0] & all == all, "sticky window is on all desktops")
    message(win, "_NET_WM_STATE", 0, Int(A("_NET_WM_STATE_STICKY")), 0, 1, 0)
    settle()
    d = dpy.longs(win, A("_NET_WM_DESKTOP"), XA_CARDINAL)
    checks.check(d?.count == 1 && d![0] & all != all, "unstick returns to one desktop (\(d?.first ?? -1))")
}

func testMoveResizeWindow(_ win: Window) {
    // Static gravity (10) with x, y, width and height: the client's position on the root.
    let flags = 10 | (1 << 8) | (1 << 9) | (1 << 10) | (1 << 11)
    message(win, "_NET_MOVERESIZE_WINDOW", flags, 300, 200, 333, 222)
    settle()
    let g = geometry(win)
    checks.check(g.w == 333 && g.h == 222, "_NET_MOVERESIZE_WINDOW resizes to 333x222 (got \(g.w)x\(g.h))")
    checks.check(g.x == 300 && g.y == 200,
                 "_NET_MOVERESIZE_WINDOW static gravity places client at 300,200 (got \(g.x),\(g.y))")
}

func testSyntheticConfigure(_ win: Window) {
    let g = geometry(win)
    var event = XEvent()
    while XCheckTypedWindowEvent(dpy, win, ConfigureNotify, &event) != 0 {}
    XResizeWindow(dpy, win, g.w, g.h)            // a request that changes nothing
    XFlush(dpy)
    var synthetic = false
    for _ in 0..<50 where !synthetic {
        while XCheckTypedWindowEvent(dpy, win, ConfigureNotify, &event) != 0 {
            if event.xconfigure.send_event != 0 { synthetic = true }
        }
        sleepMs(10)
    }
    checks.check(synthetic, "no-op ConfigureRequest answered with synthetic ConfigureNotify (ICCCM 4.1.5)")
}

func testShape() {
    var eventBase: Int32 = 0, errorBase: Int32 = 0
    guard XShapeQueryExtension(dpy, &eventBase, &errorBase) != 0 else {
        print("SKIP shape: no extension")
        return
    }
    let win = create(120, 120)
    var rect = XRectangle(x: 30, y: 30, width: 60, height: 60)
    XShapeCombineRectangles(dpy, win, ShapeBounding, 0, 0, &rect, 1, ShapeSet, Unsorted)
    checks.check(mapAndWait(win), "shaped window managed")
    settle()
    let frame = dpy.parent(of: win) ?? 0
    var bounding: Int32 = 0, clip: Int32 = 0, bx: Int32 = 0, by: Int32 = 0, cx: Int32 = 0, cy: Int32 = 0
    var bw: UInt32 = 0, bh: UInt32 = 0, cw: UInt32 = 0, ch: UInt32 = 0
    XShapeQueryExtents(dpy, frame, &bounding, &bx, &by, &bw, &bh, &clip, &cx, &cy, &cw, &ch)
    checks.check(bounding != 0, "frame of a shaped client is shaped")
    XDestroyWindow(dpy, win)
    settle()
}

func testInitialState() {
    let win = create(160, 100)
    dpy.setLongs(win, A("_NET_WM_STATE"), XA_ATOM,
                 [Int(A("_NET_WM_STATE_SKIP_TASKBAR")), Int(A("_NET_WM_STATE_ABOVE"))])
    checks.check(mapAndWait(win), "window with initial _NET_WM_STATE managed")
    settle()
    checks.check(dpy.has(win, A("_NET_WM_STATE"), A("_NET_WM_STATE_SKIP_TASKBAR")), "initial SKIP_TASKBAR kept")
    checks.check(dpy.has(win, A("_NET_WM_STATE"), A("_NET_WM_STATE_ABOVE")), "initial ABOVE kept")
    XDestroyWindow(dpy, win)
    settle()
}

func testSyncSetup() {
    var eventBase: Int32 = 0, errorBase: Int32 = 0, major: Int32 = 3, minor: Int32 = 0
    guard XSyncQueryExtension(dpy, &eventBase, &errorBase) != 0, XSyncInitialize(dpy, &major, &minor) != 0 else {
        print("SKIP sync: no extension")
        return
    }
    let win = create(160, 100)
    let counter = XSyncCreateCounter(dpy, XSyncValue(hi: 0, lo: 0))
    var protocols = [A("WM_DELETE_WINDOW"), A("_NET_WM_SYNC_REQUEST")]
    XSetWMProtocols(dpy, win, &protocols, 2)
    dpy.setLongs(win, A("_NET_WM_SYNC_REQUEST_COUNTER"), XA_CARDINAL, [Int(counter)])
    checks.check(mapAndWait(win), "sync-capable window managed")
    settle()
    // _NET_WM_MOVERESIZE needs a pressed button; without one the WM must not
    // start a drag and leave the pointer grabbed.
    message(win, "_NET_WM_MOVERESIZE", 100, 100, 8, 1, 1)
    settle()
    let grab = XGrabPointer(dpy, root, 0, UInt32(ButtonPressMask), GrabModeAsync, GrabModeAsync, 0, 0, 0)
    checks.check(grab == GrabSuccess, "_NET_WM_MOVERESIZE without a pressed button leaves the pointer free")
    if grab == GrabSuccess { XUngrabPointer(dpy, 0) }
    XSyncDestroyCounter(dpy, counter)
    XDestroyWindow(dpy, win)
    settle()
}

/// A window that was started before the user last used the active one.
func testUserTime() {
    let first = create(200, 120), late = create(200, 120), quiet = create(200, 120)
    dpy.setLongs(first, A("_NET_WM_USER_TIME"), XA_CARDINAL, [5000])
    dpy.setLongs(late, A("_NET_WM_USER_TIME"), XA_CARDINAL, [4000])
    dpy.setLongs(quiet, A("_NET_WM_USER_TIME"), XA_CARDINAL, [0])
    func active() -> Int? { dpy.longs(root, A("_NET_ACTIVE_WINDOW"), XA_WINDOW)?.first }
    checks.check(mapAndWait(first), "window with a user time managed")
    settle()
    checks.check(active() == Int(first), "a new window takes the focus")
    checks.check(mapAndWait(late) && mapAndWait(quiet), "older windows managed")
    settle()
    checks.check(active() == Int(first), "windows with an older or zero user time leave the focus")
    checks.check(dpy.has(late, A("_NET_WM_STATE"), A("_NET_WM_STATE_DEMANDS_ATTENTION")), "they ask for attention")
    for window in [first, late, quiet] { XDestroyWindow(dpy, window) }
    settle()
}

/// 22 logical pixels; run the check with the CDE_SCALE of the desktop.
let iconSize = ProcessInfo.processInfo.environment["CDE_SCALE"] == "2" ? Int32(44) : 22

/// Docks an icon in the system tray, as a program of an old toolkit does.
func testTray() {
    let tray = XGetSelectionOwner(dpy, A("_NET_SYSTEM_TRAY_S\(dpy.screen)"))
    checks.check(tray != 0, "the system tray has an owner")
    guard tray != 0 else { return }
    let icon = create(64, 64)
    XSetWindowBackground(dpy, icon, 0xFF2020)
    dpy.setLongs(icon, A("_XEMBED_INFO"), A("_XEMBED_INFO"), [0, 1])
    var event = XEvent()
    event.xclient.type = ClientMessage
    event.xclient.window = tray
    event.xclient.message_type = A("_NET_SYSTEM_TRAY_OPCODE")
    event.xclient.format = 32
    event.xclient.data.l = (0, 0, Int(icon), 0, 0)
    XSendEvent(dpy, tray, 0, NoEventMask, &event)
    settle()
    checks.check(dpy.parent(of: icon) == tray, "the icon is in the tray")
    var attributes = XWindowAttributes()
    XGetWindowAttributes(dpy, icon, &attributes)
    checks.check(attributes.map_state == IsViewable && attributes.width == iconSize, "the icon is shown at its size")
    XResizeWindow(dpy, icon, 100, 100)
    settle()
    checks.check(geometry(icon).w == UInt32(iconSize), "the icon cannot grow")
    if let pause = ProcessInfo.processInfo.environment["EWMHCHECK_PAUSE"].flatMap(Int.init) { sleepMs(pause) }
    dpy.setLongs(icon, A("_XEMBED_INFO"), A("_XEMBED_INFO"), [0, 0])
    settle()
    XGetWindowAttributes(dpy, icon, &attributes)
    checks.check(attributes.map_state == IsUnmapped, "the icon hides when its program says so")
    XDestroyWindow(dpy, icon)
    settle()
}

testSupportingWindow()
testUserTime()
testTray()
testTypes()
let win = create(320, 200)
checks.check(mapAndWait(win), "normal window managed")
settle()
testSyntheticConfigure(win)
testFullscreen(win)
testSticky(win)
testMoveResizeWindow(win)
XDestroyWindow(dpy, win)
settle()
testShape()
testInitialState()
testSyncSetup()
XCloseDisplay(dpy)
checks.finish()
