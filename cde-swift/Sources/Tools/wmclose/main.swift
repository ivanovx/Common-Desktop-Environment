import CX11
import Foundation
import WMToolSupport

// wmclose: presses the frame X button of every managed window.
//   DISPLAY=:5 wmclose [delay-ms]
//
// Reads _NET_CLIENT_LIST, finds each client's frame (its parent), works out
// where the close control is from the default dtwm FrameMetrics (border 4,
// title 30, control 15, inset 8), and sends ButtonPress/ButtonRelease to the
// frame: the events the window manager gets from a real click on the button.

let delay = CommandLine.arguments.count > 1 ? Int(CommandLine.arguments[1]) ?? 150 : 150
let display = openDisplay("wmclose")
ignoreXErrors()

func sendButton(_ frame: Window, press: Bool, x: Int32, y: Int32, rootX: Int32, rootY: Int32) {
    var event = XEvent()
    event.xbutton.type = press ? ButtonPress : ButtonRelease
    event.xbutton.window = frame
    event.xbutton.root = display.root
    event.xbutton.subwindow = 0
    event.xbutton.time = 0
    event.xbutton.x = x
    event.xbutton.y = y
    event.xbutton.x_root = rootX
    event.xbutton.y_root = rootY
    event.xbutton.button = UInt32(Button1)
    event.xbutton.state = press ? 0 : UInt32(Button1Mask)
    event.xbutton.same_screen = 1
    XSendEvent(display, frame, 0, press ? ButtonPressMask : ButtonReleaseMask, &event)
    XFlush(display)
}

guard let clients = display.longs(display.root, display.atom("_NET_CLIENT_LIST"), XA_WINDOW) else {
    print("no _NET_CLIENT_LIST")
    exit(1)
}
print("closing \(clients.count) managed windows")
for client in clients.map({ Window(UInt(bitPattern: $0)) }) {
    // Desktop and dock windows are not framed.
    guard let frame = display.parent(of: client), frame != display.root else { continue }
    var attributes = XWindowAttributes()
    guard XGetWindowAttributes(display, frame, &attributes) != 0 else { continue }
    let border: Int32 = 4, title: Int32 = 30, size: Int32 = 15, inset: Int32 = 8
    let x = attributes.width - border - inset - size + size / 2
    let y = border + (title - size) / 2 + size / 2
    print("  click X on 0x\(String(client, radix: 16)) (\(display.name(of: client) ?? "?")) "
          + "frame 0x\(String(frame, radix: 16)) at \(x),\(y)")
    sendButton(frame, press: true, x: x, y: y, rootX: attributes.x + x, rootY: attributes.y + y)
    sleepMs(30)
    sendButton(frame, press: false, x: x, y: y, rootX: attributes.x + x, rootY: attributes.y + y)
    sleepMs(delay)
}
XCloseDisplay(display)
