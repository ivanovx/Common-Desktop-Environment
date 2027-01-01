import EDSBus
import EDSWork
import CX11
import DtTaskCore
import Foundation
import MotifControls
import MotifDesktop
import MotifGraphics
import MotifX11

/// The display, the bus and the background work of the Task Manager.
/// Everything belongs to the X thread; workers report through `mailbox`.
final class TaskApp {
    let display: OpaquePointer
    let forms: FormContext
    let scheduler = TimerScheduler()
    private let router = XEventRouter(), mailbox = MainThreadMailbox()
    private let bus: DesktopBus?
    private let sampler = TaskSampler()
    private var isSampling = false
    private var isRunning = true

    /// Between two samples, in seconds.
    static let interval = 2.0

    init?(bus: DesktopBus?) {
        guard let display = XOpenDisplay(nil) else { return nil }
        self.display = display
        self.bus = bus
        let screen = XDefaultScreen(display)
        let blitter = XImageBlitter(display: display, root: XRootWindow(display, screen), visual: XDefaultVisual(display, screen),
                                    depth: XDefaultDepth(display, screen))
        forms = FormContext(blitter: blitter, router: router, instance: "dttaskman", className: "Dttaskman")
        _ = fcntl(XConnectionNumber(display), F_SETFD, FD_CLOEXEC)
    }

    func run() {
        let window = TaskWindow(self)
        window.show()
        let mailbox = mailbox
        try? bus?.handle([DesktopOperation.taskManager]) { [weak window] request in
            mailbox.post { window?.present() }
            request.reply()
        }
        let loop = X11EventLoop(display: display, scheduler: scheduler, mailbox: mailbox) { [router] in _ = router.route(&$0) }
        withExtendedLifetime(window) { loop.run(while: { isRunning }) }
        bus?.close()
        XCloseDisplay(display)
    }

    func quit() { isRunning = false }

    /// One sample at a time: on a busy computer the next one waits.
    func sample(_ done: @escaping (TaskSample) -> Void) {
        guard !isSampling else { return }
        isSampling = true
        background({ [sampler] in sampler.sample() }, then: { [weak self] in
            self?.isSampling = false
            done($0)
        })
    }

    func background<T: Sendable>(_ work: @escaping @Sendable () -> T, then done: @escaping (T) -> Void) {
        let mailbox = mailbox
        BackgroundWork.run {
            let result = work()
            mailbox.post { done(result) }
        }
    }

    /// Nil, or why it did not start.
    func openTerminal(_ command: [String]) -> String? {
        DesktopLauncher.run([LaunchMenuModel.desktopBinary("dtterm"), "-e"] + command).map { "\($0)" }
    }
}
