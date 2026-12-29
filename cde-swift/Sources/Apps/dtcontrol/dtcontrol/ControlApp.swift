import CDEWork
import CDEBus
import CX11
import DesktopModel
import DtControlCore
import DtPanelCore
import Foundation
import enum DtSvcCore.ShortCommand
import MotifControls
import MotifDesktop
import MotifDtSvc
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
    let preferences: SessionPreferences
    private let bus: DesktopBus?
    private let icons: DesktopIconCache
    private var window: ControlPanelWindow?
    private var isRunning = true

    init?(display name: String?, bus: DesktopBus?) {
        guard let display = XOpenDisplay(name) else { return nil }
        self.display = display
        self.bus = bus
        preferences = SessionPreferences(display: display)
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

    /// A change of the system, in a terminal that asks for the password.
    func runAsRoot(_ argv: [String], what: String) { open([(RootCommand.argv(argv), true)], what: what) }

    /// Runs `argv` in the background; `completion` gets its output here.
    func execute(_ argv: [String], completion: ((String) -> Void)? = nil) {
        let mailbox = mailbox
        BackgroundWork.run {
            let output = Self.capture(argv)
            guard let completion else { return }
            mailbox.post { completion(output) }
        }
    }

    /// Work off the X thread (reading the libraries, the status files).
    func background<T>(_ work: @escaping @Sendable () -> T, then done: @escaping (T) -> Void) {
        let mailbox = mailbox
        BackgroundWork.run {
            let value = work()
            nonisolated(unsafe) let result = value
            mailbox.post { done(result) }
        }
    }

    static func capture(_ argv: [String]) -> String {
        guard let program = argv.first, let path = CommandFinder.find(program) else { return "" }
        // Not Foundation's Process: see ShortCommand.
        return ShortCommand.run(path, Array(argv.dropFirst()), capture: true, quietErrors: true)?.text ?? ""
    }

    func report(_ text: String) {
        FileHandle.standardError.write(Data("dtcontrol: \(text)\n".utf8))
        guard let window else { return }
        MessageForm(forms, owner: window, title: "Control Panel", text: text)
    }

    // MARK: settings of the session

    /// `size` in logical pixels, 0 for the one that fits the screen.
    func setCursor(theme: String, size: Int) {
        let pixels = DisplayScale.physical(size)
        preferences.add(resources: "Xcursor.theme: \(theme)\nXcursor.size: \(pixels)\n")
        CursorLibrary.show(theme: theme, size: size == 0 ? nil : pixels, on: display, root: root)
    }

    func setTextSize(percent: Int) {
        let dpi = TextScale.dotsPerInch(current: TextScale.dotsPerInch(in: preferences.resources), oldPercent: TextScale.percent,
                                        percent: percent, displayFactor: DisplayScale.factor)
        preferences.add(resources: "\(TextScale.resource): \(percent)\nXft.dpi: \(dpi)\n")
        TextScale.set(percent: percent)
    }

    private var localePath: String { SessionLocale.defaultPath(home: ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory()) }
    var locale: SessionLocale { SessionLocale.load(from: localePath) }

    func changeLocale(_ change: (inout SessionLocale) -> Void) {
        var locale = locale
        change(&locale)
        do { try locale.save(to: localePath) } catch { report("cannot write \(localePath): \(error)") }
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
        let names = XkbRules.names(display: display, root: root)
        return names.isEmpty ? KeyboardSetup(layouts: [], options: []) : KeyboardSetup(rulesNames: names)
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
