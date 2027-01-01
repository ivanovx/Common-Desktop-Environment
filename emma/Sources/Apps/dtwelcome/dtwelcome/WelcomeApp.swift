import CX11
import DtPanelCore
import DtWelcomeCore
import Foundation
import MotifControls
import MotifDesktop
import MotifGraphics
import MotifX11

/// The display, the icons and the event loop of the welcome window.
final class WelcomeApp {
    let display: OpaquePointer
    let forms: FormContext
    let iconDirectories = FpLoader().iconDirectories()
    let state: WelcomeState
    private let home: String
    private let router = XEventRouter(), mailbox = MainThreadMailbox()
    private let icons: DesktopIconCache
    private var isRunning = true

    init?(display name: String?, home: String, state: WelcomeState) {
        guard let display = XOpenDisplay(name) else { return nil }
        self.display = display
        self.home = home
        self.state = state
        let screen = XDefaultScreen(display), root = XRootWindow(display, screen)
        let blitter = XImageBlitter(display: display, root: root, visual: XDefaultVisual(display, screen),
                                    depth: XDefaultDepth(display, screen))
        forms = FormContext(blitter: blitter, router: router, instance: "dtwelcome", className: "Dtwelcome")
        icons = DesktopIconCache(edsIconDirectories: iconDirectories)
        _ = fcntl(XConnectionNumber(display), F_SETFD, FD_CLOEXEC)
    }

    func run() {
        let window = WelcomeWindow(self)
        window.show()
        save(always: state.showsAlways)
        let loop = X11EventLoop(display: display, scheduler: TimerScheduler(), mailbox: mailbox) { [router] in _ = router.route(&$0) }
        withExtendedLifetime(window) { loop.run(while: { isRunning }, onBatchEnd: {}) }
        XCloseDisplay(display)
    }

    func quit() { isRunning = false }

    func save(always: Bool) {
        do { try state.save(always: always) } catch { report("cannot write \(state.path): \(error)") }
    }

    func open(_ topic: WelcomeTopic) {
        var command = topic.command(home: home)
        command[0] = LaunchMenuModel.desktopBinary(command[0])
        if let error = DesktopLauncher.run(command) { report("cannot start \(command[0]): \(error)") }
    }

    private func report(_ text: String) { FileHandle.standardError.write(Data("dtwelcome: \(text)\n".utf8)) }

    /// Nil until it is loaded; then `loaded` is called.
    func icon(_ key: String, size: Int, loaded: @escaping () -> Void) -> OpaquePointer? {
        if let surface = icons.surface(for: key, size: size) { return surface }
        icons.preload([key], sizes: [size], deliver: { [mailbox] in mailbox.post($0) }, completion: loaded)
        return nil
    }
}
