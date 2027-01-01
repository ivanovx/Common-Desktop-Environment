import EDSGeometry
import CX11
import DtSvc
import DtSvcCore
import MotifControls
import MotifDtSvc
import MotifGraphics
import MotifX11

/// Runs a saver in a small window of the dialog. The saver is an action; it
/// finds the window in DTSAVERINFO and tells a window of its own, through
/// which it is ended.
final class SaverPreview: XEventTarget {
    private let app: StyleApp
    private let invoker: ActionInvoker, dialogs: ActionDialogs
    private let register: Atom
    private var window: Window = 0
    /// The saver that shall run; those with another number come too late.
    private var serial: UInt16 = 0
    private var running: Window?

    init(_ app: StyleApp, database: DesktopDatabase, parent: Window, frame: PixelRect) {
        self.app = app
        dialogs = ActionDialogs(blitter: app.blitter, root: app.root, router: app.router)
        invoker = ActionInvoker(database: database, environment: app.environment, interface: dialogs, deliver: { [mailbox = app.mailbox] in mailbox.post($0) })
        register = XInternAtom(app.display, "_DT_SAVER_REGISTER", 0)
        let black = XBlackPixel(app.display, app.forms.screen)
        window = XCreateSimpleWindow(app.display, parent, Int32(DisplayScale.physical(frame.x)), Int32(DisplayScale.physical(frame.y)),
                                     UInt32(DisplayScale.physical(frame.width)), UInt32(DisplayScale.physical(frame.height)), 0, black, black)
        XMapWindow(app.display, window)
        app.router.register(window, self)
    }

    func start(_ action: String) {
        stop()
        invoker.launcher.environment["DTSAVERINFO"] = "\(serial) 1 \(String(window, radix: 16))"
        // Before the saver looks for it.
        XSync(app.display, 0)
        invoker.invoke(action)
    }

    func stop() {
        serial &+= 1
        if let running { XKillClient(app.display, running) }
        running = nil
        XClearWindow(app.display, window)
        XFlush(app.display)
    }

    func handle(_ event: inout XEvent) -> Bool {
        guard event.type == XEventKind.clientMessage, event.xclient.message_type == register else { return false }
        let saver = Window(bitPattern: event.xclient.data.l.2)
        if event.xclient.data.l.1 == Int(serial), running == nil {
            running = saver
        } else {
            XKillClient(app.display, saver)
            XFlush(app.display)
        }
        return true
    }
}
