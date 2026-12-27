import CCairo
import CX11
import DtPanelCore
import DtStyleCore
import DtSvcCore
import DtwmCore
import Foundation
import MotifControls
import MotifDesktop
import MotifDtSvc
import MotifGraphics
import MotifX11

/// What all windows of the Style Manager share. Everything belongs to the
/// main (X) thread; workers report back through `mailbox`.
final class StyleApp {
    let display: OpaquePointer
    let environment = ProcessInfo.processInfo.environment
    let blitter: XImageBlitter
    let router = XEventRouter(), mailbox = MainThreadMailbox(), scheduler = TimerScheduler()
    let forms: FormContext
    let session: SessionClient
    let workspaces: WorkspaceClient
    private let icons: DesktopIconCache
    private let atoms: AtomTable
    private var dialogs: [StyleComponent: StyleDialog] = [:]
    private(set) var main: MainForm?
    private var isRunning = true

    init?(display name: String?) {
        guard let display = XOpenDisplay(name) else { return nil }
        self.display = display
        let screen = XDefaultScreen(display), root = XRootWindow(display, screen)
        blitter = XImageBlitter(display: display, root: root, visual: XDefaultVisual(display, screen), depth: XDefaultDepth(display, screen))
        forms = FormContext(blitter: blitter, router: router, instance: "dtstyle", className: "Dtstyle")
        session = SessionClient(display: display, root: root)
        workspaces = WorkspaceClient(display: display, root: root)
        icons = DesktopIconCache(cdeIconDirectories: FpLoader().iconDirectories())
        atoms = AtomTable(display: display, names: ["RESOURCE_MANAGER", "_DT_SM_PREFERENCES", "UTF8_STRING", "STYLE_LOCK"])
        // Savers and the session manager may end at any moment, and their
        // windows with them.
        XSetErrorHandler { _, _ in 0 }
        _ = fcntl(XConnectionNumber(display), F_SETFD, FD_CLOEXEC)
    }

    var root: Window { forms.root }

    // MARK: running

    func run(open: [StyleComponent]) {
        let main = MainForm(self)
        // `_DtGetLock`: one Style Manager for a display.
        let lock = atoms["STYLE_LOCK"]
        if XGetSelectionOwner(display, lock) != 0 {
            MessageForm(forms, owner: nil, title: "Notice", text: "Style Manager is already running,\nsecond attempt aborted.") { [weak self] _ in
                self?.quit()
            }
        } else {
            XSetSelectionOwner(display, lock, main.window, 0)
            self.main = main
            main.show()
            open.forEach(show)
        }
        let loop = X11EventLoop(display: display, scheduler: scheduler, mailbox: mailbox) { [router] in _ = router.route(&$0) }
        withExtendedLifetime(main) { loop.run(while: { isRunning }, onBatchEnd: {}) }
        dialogs.values.forEach { $0.hide() }
        XSync(display, 0)
        XCloseDisplay(display)
    }

    func quit() { isRunning = false }

    func show(_ component: StyleComponent) {
        let dialog = dialogs[component] ?? makeDialog(component)
        dialogs[component] = dialog
        dialog.show()
        openDialogsChanged()
    }

    private func makeDialog(_ component: StyleComponent) -> StyleDialog {
        switch component {
        case .color: ColorDialog(self)
        case .font: FontDialog(self)
        case .backdrop: BackdropDialog(self)
        case .keyboard: KeyboardDialog(self)
        case .mouse: MouseDialog(self)
        case .beep: BeepDialog(self)
        case .screen: ScreenDialog(self)
        case .window: WindowDialog(self)
        case .startup: StartupDialog(self)
        }
    }

    /// The session brings the open dialogs back with this command.
    func openDialogsChanged() {
        guard let main else { return }
        let open = StyleComponent.allCases.filter { dialogs[$0]?.isShown == true }
        var words = StyleOptions.command(CommandLine.arguments.first ?? "dtstyle", open: open).map { strdup($0) }
        XSetCommand(display, main.window, &words, Int32(words.count))
        words.forEach { free($0) }
    }

    // MARK: icons

    /// Nil until it is loaded; then `loaded` is called.
    func icon(_ key: String, size: Int, loaded: @escaping () -> Void) -> OpaquePointer? {
        if let surface = icons.surface(for: key, size: size) { return surface }
        icons.preload([key], sizes: [size], deliver: { [mailbox] in mailbox.post($0) }, completion: loaded)
        return nil
    }

    // MARK: resources

    private var properties: XProperties { XProperties(display: display, utf8String: atoms["UTF8_STRING"]) }

    private func text(of property: Atom) -> String {
        properties.readBytes(from: XRootWindow(display, 0), property: property, limit: 1 << 20)
            .map { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) } ?? ""
    }

    /// A resource as a program of this name and class gets it, as the
    /// server has it now.
    func resource(_ names: [String], _ classes: [String]) -> String? {
        ResourceDatabase(text(of: atoms["RESOURCE_MANAGER"])).value(names: names, classes: classes)
    }

    /// A resource of the Style Manager itself.
    func resource(_ name: String) -> String? { resource(["dtstyle", name], ["Dtstyle", name.prefix(1).uppercased() + name.dropFirst()]) }

    /// `_DtAddToResource`: programs that start from now on see it, and the
    /// session keeps it.
    func add(resources: String) {
        guard !resources.isEmpty else { return }
        let new = ResourceEntries(resources)
        for name in ["RESOURCE_MANAGER", "_DT_SM_PREFERENCES"] {
            let bytes = Array(new.merged(over: ResourceEntries(text(of: atoms[name]))).utf8) + [0]
            properties.writeBytes(bytes, to: XRootWindow(display, 0), property: atoms[name], type: XPredefinedAtom.string)
        }
        XFlush(display)
    }
}
