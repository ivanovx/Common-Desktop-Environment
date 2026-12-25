import CDEBus
import CX11
import DtControlCore
import DtPanelCore
import Foundation
import MotifControls
import MotifDesktop
import MotifGraphics
import MotifX11

/// What the window of the Control Panel shares: the display, the bus, the
/// panel settings and the background work. Everything belongs to the X
/// thread; workers and the bus report back through `mailbox`.
final class ControlApp {
    let display: OpaquePointer
    let blitter: XImageBlitter
    let router = XEventRouter(), mailbox = MainThreadMailbox(), scheduler = TimerScheduler()
    let forms: FormContext
    /// The settings dtwm keeps for its applets; this program changes them
    /// and tells dtwm on the bus.
    let settings = AppletSettings()
    private let bus: DesktopBus?
    private let icons: DesktopIconCache
    private var window: ControlPanelWindow?
    private var isRunning = true

    init?(display name: String?, bus: DesktopBus?) {
        guard let display = XOpenDisplay(name) else { return nil }
        self.display = display
        self.bus = bus
        let screen = XDefaultScreen(display), root = XRootWindow(display, screen)
        blitter = XImageBlitter(display: display, root: root, visual: XDefaultVisual(display, screen),
                                depth: XDefaultDepth(display, screen))
        forms = FormContext(blitter: blitter, router: router, instance: "dtcontrol", className: "Dtcontrol")
        icons = DesktopIconCache(cdeIconDirectories: FpLoader().iconDirectories())
        _ = fcntl(XConnectionNumber(display), F_SETFD, FD_CLOEXEC)
        settings.onSave = { [weak self] in self?.settingsSaved() }
    }

    func run(page: ControlPage) {
        let window = ControlPanelWindow(self, page: page)
        self.window = window
        window.show()
        startBus()
        let loop = X11EventLoop(display: display, scheduler: scheduler, mailbox: mailbox) { [router] in
            _ = router.route(&$0)
        }
        withExtendedLifetime(window) { loop.run(while: { isRunning }, onBatchEnd: {}) }
        bus?.close()
        XSync(display, 0)
        XCloseDisplay(display)
    }

    func quit() { isRunning = false }

    // MARK: the bus

    /// Shows the page other programs ask for, and follows the panel
    /// settings when dtwm changes them.
    private func startBus() {
        guard let bus else { return }
        let mailbox = mailbox
        do {
            try bus.handle([DesktopOperation.controlPanel]) { [weak self] request in
                let page = ControlPage(name: request.file ?? "")
                mailbox.post { self?.window?.present(page) }
                request.reply()
            }
        } catch {
            report("another program shows the Control Panel: \(error)")
        }
        try? bus.observe([DesktopOperation.panelAppletsChanged]) { [weak self] _, arguments in
            guard !DesktopOperation.isOwn(arguments) else { return }
            mailbox.post {
                self?.settings.reload()
                self?.window?.settingsChangedElsewhere()
            }
        }
    }

    /// Several keys change at once: one notice for them.
    private func settingsSaved() {
        scheduler.schedule("notice", after: 0.2) { [weak self] in
            self?.bus?.notify(DesktopOperation.panelAppletsChanged, [DesktopOperation.senderArgument])
        }
    }

    var hasBus: Bool { bus != nil }

    // MARK: programs and commands

    /// Starts a desktop program (in the CDE bin directory) or any other.
    func start(_ argv: [String]) {
        guard let program = argv.first else { return }
        var command = argv
        if !program.hasPrefix("/") {
            let desktop = LaunchMenuModel.desktopBinary(program)
            if desktop.hasPrefix("/") { command[0] = desktop }
        }
        if let error = DesktopLauncher.run(command) { report("cannot start \(program): \(error)") }
    }

    /// Opens the first installed of `programs`; terminal ones in dtterm.
    func open(_ programs: [(argv: [String], terminal: Bool)], what: String) {
        guard let choice = programs.first(where: { CommandFinder.find($0.argv[0]) != nil }) else {
            return report("no program to open the \(what) is installed")
        }
        start(choice.terminal ? [LaunchMenuModel.desktopBinary("dtterm"), "-e"] + choice.argv : choice.argv)
    }

    /// Opens a dialog of the Style Manager.
    func style(_ dialog: String) { start(["dtstyle", "-open", dialog]) }

    /// Runs `argv` in the background; `completion` gets its output here.
    func execute(_ argv: [String], completion: ((String) -> Void)? = nil) {
        let mailbox = mailbox
        DispatchQueue.global(qos: .utility).async {
            let output = Self.capture(argv)
            guard let completion else { return }
            mailbox.post { completion(output) }
        }
    }

    /// Work off the X thread (reading the libraries, the status files).
    func background<T>(_ work: @escaping @Sendable () -> T, then done: @escaping (T) -> Void) {
        let mailbox = mailbox
        DispatchQueue.global(qos: .utility).async {
            let value = work()
            nonisolated(unsafe) let result = value
            mailbox.post { done(result) }
        }
    }

    static func capture(_ argv: [String]) -> String {
        guard let program = argv.first, let path = CommandFinder.find(program) else { return "" }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = Array(argv.dropFirst())
        let out = Pipe()
        process.standardOutput = out
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        do { try process.run() } catch { return "" }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }

    func report(_ text: String) {
        FileHandle.standardError.write(Data("dtcontrol: \(text)\n".utf8))
        guard let window else { return }
        MessageForm(forms, owner: window, title: "Control Panel", text: text)
    }

    // MARK: icons

    /// Nil until it is loaded; then `loaded` is called.
    func icon(_ key: String, size: Int, loaded: @escaping () -> Void) -> OpaquePointer? {
        if let surface = icons.surface(for: key, size: size) { return surface }
        icons.preload([key], sizes: [size], deliver: { [mailbox] in mailbox.post($0) }, completion: loaded)
        return nil
    }

    // MARK: the X server

    var root: Window { forms.root }

    /// `_XKB_RULES_NAMES` of the root window: the keyboard the server has.
    func keyboardSetup() -> KeyboardSetup {
        let property = XInternAtom(display, "_XKB_RULES_NAMES", 0)
        var type: Atom = 0
        var format: Int32 = 0
        var count: UInt = 0
        var remaining: UInt = 0
        var data: UnsafeMutablePointer<UInt8>?
        let status = XGetWindowProperty(display, root, property, 0, 1024, 0, Atom(31) /* STRING */,
                                        &type, &format, &count, &remaining, &data)
        defer { if let data { XFree(data) } }
        guard status == 0, format == 8, let data else { return KeyboardSetup(layouts: [], options: []) }
        let bytes = Array(UnsafeBufferPointer(start: data, count: Int(count)))
        let names = bytes.split(separator: 0, omittingEmptySubsequences: false).map { String(decoding: $0, as: UTF8.self) }
        return KeyboardSetup(rulesNames: names)
    }

    /// The X server and the screen, for the Display and About pages.
    var displayRows: [InfoRow] {
        let screen = XDefaultScreen(display)
        let width = XDisplayWidth(display, screen), height = XDisplayHeight(display, screen)
        let millimeters = XDisplayWidthMM(display, screen)
        var rows = [InfoRow("Screen", "\(width) × \(height) pixels, \(XDefaultDepth(display, screen))-bit color")]
        if millimeters > 0 {
            let dpi = Int((Double(width) * 25.4 / Double(millimeters)).rounded())
            rows.append(InfoRow("Resolution", "\(dpi) dots per inch"))
        }
        let vendor = XServerVendor(display).map { String(cString: $0) } ?? "unknown"
        let release = Int(XVendorRelease(display))
        rows.append(InfoRow("X server", "\(vendor) \(Self.xorgRelease(release))"))
        rows.append(InfoRow("X protocol", "\(XProtocolVersion(display)).\(XProtocolRevision(display))"))
        rows.append(InfoRow("Screens", "\(XScreenCount(display))"))
        return rows
    }

    /// X.Org writes 1.21.1 as 12101000.
    static func xorgRelease(_ value: Int) -> String {
        guard value >= 10_000_000 else { return String(value) }
        return "\(value / 10_000_000).\(value / 100_000 % 100).\(value / 1000 % 100)"
    }
}
