import CX11
import DtSvc
import DtSvcCore
import DtwmCore
import Foundation
import MotifControls
import MotifGraphics
import MotifX11

/// What every program with form windows needs: the display, the event loop,
/// its resources, the desktop database and the session. Everything belongs
/// to the main (X) thread; workers report back through `mailbox`.
open class DesktopProgram {
    public let display: OpaquePointer
    public let environment = ProcessInfo.processInfo.environment
    public let blitter: XImageBlitter
    public let router = XEventRouter(), mailbox = MainThreadMailbox(), scheduler = TimerScheduler()
    public let forms: FormContext
    /// "dtcalc" and "Dtcalc", in resources and in WM_CLASS.
    public let name: String, className: String
    /// Resources that win over those of the display: the options and a
    /// restored session.
    public var overrides = ""
    private let properties: XProperties
    private var isRunning = true
    private lazy var database = ResourceDatabase(Self.text(of: "RESOURCE_MANAGER", properties, forms.root) + "\n" + overrides)

    /// Nil when there is no display.
    public init?(display displayName: String?, name: String, className: String) {
        guard let display = XOpenDisplay(displayName) else { return nil }
        self.display = display
        self.name = name
        self.className = className
        let screen = XDefaultScreen(display)
        blitter = XImageBlitter(display: display, root: XRootWindow(display, screen), visual: XDefaultVisual(display, screen),
                                depth: XDefaultDepth(display, screen))
        forms = FormContext(blitter: blitter, router: router, instance: name, className: className)
        properties = XProperties(display: display, utf8String: XInternAtom(display, "UTF8_STRING", 0))
        // Windows of other programs may go away at any moment.
        XSetErrorHandler { _, _ in 0 }
        _ = fcntl(XConnectionNumber(display), F_SETFD, FD_CLOEXEC)
        signal(SIGPIPE, SIG_IGN)
        // Actions and programs that start from here use the same display.
        if let displayName { setenv("DISPLAY", displayName, 1) }
    }

    // MARK: running

    /// Until `quit()`.
    open func run() {
        let loop = X11EventLoop(display: display, scheduler: scheduler, mailbox: mailbox) { [router] in _ = router.route(&$0) }
        loop.run(while: { isRunning }, onBatchEnd: {})
        XSync(display, 0)
        XCloseDisplay(display)
    }

    open func quit() { isRunning = false }

    /// Runs `work` away from the X thread and `then` on it.
    public func inBackground<Result>(_ work: @escaping () -> Result, then: @escaping (Result) -> Void) {
        Thread.detachNewThread { [mailbox] in
            let result = work()
            mailbox.post { then(result) }
        }
    }

    // MARK: resources

    private static func text(of property: String, _ properties: XProperties, _ root: Window) -> String {
        properties.readBytes(from: root, property: XInternAtom(properties.display, property, 0), limit: 1 << 20)
            .map { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) } ?? ""
    }

    /// A resource of this program: `name.option`, class `Class.Option`.
    public func resource(_ option: String) -> String? {
        database.value(names: [name, option], classes: [className, option.prefix(1).uppercased() + option.dropFirst()])
    }

    /// `XtRBoolean`.
    public func flag(_ option: String) -> Bool? {
        resource(option).map { ["true", "yes", "on", "1"].contains($0.trimmingCharacters(in: .whitespaces).lowercased()) }
    }

    // MARK: actions

    private lazy var dialogs = ActionDialogs(blitter: blitter, root: forms.root, router: router)
    public private(set) lazy var actions: ActionInvoker = {
        let invoker = ActionInvoker(database: .load(environment: environment), environment: environment, deliver: { [mailbox] in mailbox.post($0) })
        invoker.interface = dialogs
        return invoker
    }()

    // MARK: session

    /// The directory for the session that is saved now (_DT_SAVE_MODE) or
    /// was restored (_DT_RESTORE_MODE); nil without a session manager
    /// (`getSessionPath`, SmUtil.c).
    private func sessionDirectory(_ mode: String) -> String? {
        guard let home = environment["HOME"],
              let base = SessionDirectories.create(home: home, displayName: XDisplayString(display).map { String(cString: $0) },
                                                   restoreDirectory: Self.text(of: "_DT_RESTORE_DIR", properties, forms.root)) else { return nil }
        let name = Self.text(of: mode, properties, forms.root)
        guard !name.isEmpty, !name.contains("/") else { return nil }
        let path = base + "/" + name
        return FileManager.default.fileExists(atPath: path) || SessionDirectories.make(path) ? path : nil
    }

    /// The file of `-session name`.
    public func sessionFile(_ name: String) -> String? {
        if name.hasPrefix("/") { return name }
        return sessionDirectory("_DT_RESTORE_MODE").map { $0 + "/" + name }
    }

    /// Answers WM_SAVE_YOURSELF of the session manager: `contents` goes to a
    /// file of the session, and WM_COMMAND of the window brings it back.
    /// `arguments` are those of this run that stay.
    public func savesSession(of window: FormWindow, arguments: [String] = [], contents: @escaping () -> String) {
        window.saveAction = { [unowned self, unowned window] in
            var command = [CommandLine.arguments.first ?? name] + arguments
            if let directory = sessionDirectory("_DT_SAVE_MODE") {
                let file = String(format: "dt%06x", UInt32.random(in: 0..<1 << 24))
                if (try? contents().write(toFile: directory + "/" + file, atomically: true, encoding: .utf8)) != nil {
                    command += ["-session", file]
                }
            }
            setCommand(command, of: window)
        }
    }

    /// WM_COMMAND. The session manager waits for this property to change.
    public func setCommand(_ words: [String], of window: FormWindow) {
        var words = words.map { strdup($0) }
        XSetCommand(display, window.window, &words, Int32(words.count))
        words.forEach { free($0) }
        XFlush(display)
    }
}
