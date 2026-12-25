// dtscreen: the screen savers of the desktop. The program that shows a saver
// (the session manager, the Style Manager) names its windows in DTSAVERINFO
// and ends the saver with XKillClient.

import CX11
import DtScreenCore
import DtwmCore
import Foundation

let program = (CommandLine.arguments.first.map { ($0 as NSString).lastPathComponent }) ?? "dtscreen"

func stop(_ text: String) -> Never {
    FileHandle.standardError.write(Data(text.utf8))
    exit(1)
}

let options: ScreenOptions
do {
    options = try ScreenOptions(Array(CommandLine.arguments.dropFirst()))
} catch {
    let option = (error as? ScreenOptions.Failure)?.option ?? ""
    stop("\(program):  bad command line option:  \(option).\n\n\(ScreenOptions.usage(program))"
        + "\nType \(program) -help for a full description.\n\n")
}
switch options.request {
case .help: print(ScreenOptions.help(program), terminator: ""); exit(0)
case .resources: print(ScreenOptions.defaultResources, terminator: ""); exit(0)
case .run: break
}

guard let display = XOpenDisplay(options.display) else {
    stop("\(program): unable to open display \(options.display ?? ProcessInfo.processInfo.environment["DISPLAY"] ?? "").\n")
}

var resources = ResourceDatabase(XResourceManagerString(display).map { String(cString: $0) } ?? "")
for line in options.resources { resources.merge(line) }
let dice = Dice()
let run: ScreenOptions.Run
do {
    run = try options.run(dice) { path in
        resources.value(names: [options.name] + path, classes: ["Dtscreen"] + path.map { $0.prefix(1).uppercased() + $0.dropFirst() })
    }
} catch {
    stop("\(program): unknown mode: \((error as? ScreenOptions.UnknownMode)?.name ?? "")\n\n\(ScreenOptions.usage(program))")
}

let deleteWindow = XInternAtom(display, "WM_DELETE_WINDOW", 0)
var windows: [Window]
if run.creates {
    let screen = XDefaultScreen(display), black = XBlackPixel(display, screen)
    let window = XCreateSimpleWindow(display, XRootWindow(display, screen), 0, 0, UInt32(max(100, XDisplayWidth(display, screen) - 100)),
                                     UInt32(max(100, XDisplayHeight(display, screen) - 100)), 0, black, black)
    XStoreName(display, window, "dtscreen")
    var protocols = [deleteWindow]
    XSetWMProtocols(display, window, &protocols, 1)
    XSelectInput(display, window, 1 << 15 | 1 << 17) // ExposureMask, StructureNotifyMask
    XMapWindow(display, window)
    // What is drawn earlier gets lost.
    var event = XEvent()
    repeat { XNextEvent(display, &event) } while event.type != Expose
    windows = [window]
} else {
    guard let info = ProcessInfo.processInfo.environment["DTSAVERINFO"].flatMap(SaverInfo.init) else {
        stop("\(program): Cannot locate window in which to draw. Using the -create\n"
            + "option will cause \(program) to create its own window.\n")
    }
    windows = info.windows.map { Window($0) }
    // A saver that draws nothing gets no error when its window goes.
    windows.forEach { XSelectInput(display, $0, 1 << 17) } // StructureNotifyMask
    // The other program ends this one through a window of it. It is told
    // before anything else here can fail.
    let own = XCreateSimpleWindow(display, XDefaultRootWindow(display), 0, 0, 1, 1, 0, 0, 0)
    var event = XEvent()
    event.xclient.type = ClientMessage
    event.xclient.window = windows[0]
    event.xclient.message_type = XInternAtom(display, "_DT_SAVER_REGISTER", 0)
    event.xclient.format = 32
    event.xclient.data.l = (0, Int(info.serial), Int(own), 0, 0)
    XSendEvent(display, windows[0], 0, 0, &event)
    XSync(display, 0)
}
// The end of the windows, or of the connection, is the usual end of a saver.
XSetErrorHandler { _, _ in exit(0) }
XSetIOErrorHandler { _ in exit(0) }

var inks: [Int32: ScreenInks] = [:]
var savers: [(canvas: WindowCanvas, saver: Saver, window: Window)] = []

func makeSaver(_ window: Window) {
    var attributes = XWindowAttributes()
    guard XGetWindowAttributes(display, window, &attributes) != 0, attributes.width > 0, attributes.height > 0 else { return }
    let screen = XScreenNumberOfScreen(attributes.screen)
    let colors = inks[screen] ?? ScreenInks(display, screen: screen, saturation: run.settings.saturation, isMono: run.isMono)
    inks[screen] = colors
    guard let canvas = WindowCanvas(display, window, inks: colors) else { return }
    let scene = Scene(width: canvas.width, height: canvas.height, colors: colors.ramp.count, count: run.settings.count)
    savers.removeAll { $0.window == window }
    savers.append((canvas, run.mode.saver(scene, dice), window))
}

windows.forEach(makeSaver)
_ = nice(Int32(run.nice))

while !savers.isEmpty {
    let start = ProcessInfo.processInfo.systemUptime
    for entry in savers { entry.saver.draw(on: entry.canvas, now: start) }
    // Not faster than the server draws.
    XSync(display, 0)
    let next = ProcessInfo.processInfo.systemUptime + Double(run.settings.delay) / 1_000_000
    while true {
        while XPending(display) > 0 {
            var event = XEvent()
            XNextEvent(display, &event)
            if event.type == ClientMessage, Atom(bitPattern: event.xclient.data.l.0) == deleteWindow { exit(0) }
            if event.type == DestroyNotify, windows.contains(event.xdestroywindow.window) { exit(0) }
            if event.type == ConfigureNotify,
               let old = savers.first(where: { $0.window == event.xconfigure.window })?.canvas,
               old.width != Int(event.xconfigure.width) || old.height != Int(event.xconfigure.height) {
                makeSaver(event.xconfigure.window)
            }
        }
        let left = next - ProcessInfo.processInfo.systemUptime
        guard left > 0 else { break }
        var entry = pollfd(fd: XConnectionNumber(display), events: Int16(POLLIN), revents: 0)
        _ = poll(&entry, 1, Int32((left * 1000).rounded(.up)))
    }
}
XCloseDisplay(display)
