import EDSWork
import CX11
import Foundation
import MotifX11

/// What happens when nobody uses the computer: the X server tells when its
/// screen saver comes on, then a saver program draws, and the screen is
/// locked when it is time. Nothing here wakes the computer before.
final class IdleScreen {
    /// The time counts from the last key, so the lock is not due earlier.
    var settings = SaverResources()
    /// Locks the screen.
    var lock: () -> Void = {}
    /// Runs a saver action, with DTSAVERINFO in its environment.
    var startSaver: (_ action: String, _ variable: String) -> Void = { _, _ in }

    private let display: OpaquePointer
    private let loop: SerialLoop
    private let saver: ScreenSaverExtension
    private var isOn = false
    private var timers: [SerialLoop.Token] = []
    /// Our window inside the one of the server: the saver program ends with it.
    private var window: Window?
    private var last: Int?

    /// `display` belongs to `loop`. Nil without MIT-SCREEN-SAVER.
    init?(display: OpaquePointer, loop: SerialLoop) {
        guard let saver = ScreenSaverExtension(display) else { return nil }
        (self.display, self.loop, self.saver) = (display, loop, saver)
        saver.selectChanges()
        saver.useBlackWindow()
    }

    /// True when the event was about the screen saver.
    func handle(_ event: inout XEvent) -> Bool {
        guard let isOn = saver.change(in: &event) else { return false }
        // The server repeats it with every change of picture.
        guard isOn != self.isOn else { return true }
        self.isOn = isOn
        if isOn { begin() } else { end() }
        return true
    }

    private func begin() {
        if let delay = settings.lockDelay(idle: saver.idleSeconds) { after(delay) { $0.lock() } }
        showNext()
    }

    private func end() {
        timers.forEach(loop.cancel)
        timers = []
        // The server has taken it away together with its own.
        window = nil
        // The size of the screen may have changed since.
        saver.useBlackWindow()
        XFlush(display)
    }

    private func after(_ seconds: Double, _ work: @escaping (IdleScreen) -> Void) {
        timers.append(loop.after(seconds) { [weak self] in
            guard let self, isOn else { return }
            work(self)
        })
    }

    private func showNext() {
        let actions = settings.savers
        guard !actions.isEmpty, let parent = saver.shownWindow else { return }
        let index = settings.random ? Self.other(than: last, count: actions.count) : last.map { ($0 + 1) % actions.count } ?? 0
        last = index
        let screen = XDefaultScreen(display), black = XBlackPixel(display, screen)
        let width = UInt32(XDisplayWidth(display, screen)), height = UInt32(XDisplayHeight(display, screen))
        let previous = window
        let next = XCreateSimpleWindow(display, parent, 0, 0, width, height, 0, black, black)
        XMapRaised(display, next)
        if let previous { XDestroyWindow(display, previous) }
        window = next
        // Before the saver looks for it.
        XSync(display, 0)
        startSaver(actions[index], "DTSAVERINFO=1 1 \(String(next, radix: 16))")
        if actions.count > 1, settings.cycleTimeout > 0 { after(Double(settings.cycleTimeout)) { $0.showNext() } }
    }

    static func other(than last: Int?, count: Int) -> Int {
        guard let last, count > 1, last < count else { return Int.random(in: 0..<count) }
        return (last + Int.random(in: 1..<count)) % count
    }
}
