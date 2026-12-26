// Screen savers and the lock (Screen.c).

import CX11
import DtStyleCore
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

final class ScreenDialog: StyleDialog {
    private static let previewFrame = PixelRect(x: 240, y: 40, width: 246, height: 150)
    private let saverSwitch = FormRadioGroup(x: 130, y: 12, width: 130, ["On", "Off"], selected: 0, vertical: false)
    private let list = FormList(PixelRect(x: margin, y: 40, width: 214, height: 150), [], policy: .multiple)
    private let saverTime = FormSlider(PixelRect(x: margin, y: 202, width: 472, height: 24), "Start Saver", range: ScreenSettings.timeoutRange,
                                       value: 10, valueWidth: 80) { "\($0) minutes" }
    private let cycle = FormSlider(PixelRect(x: margin, y: 230, width: 472, height: 24), "Time Per Saver", range: ScreenSettings.cycleRange,
                                   value: 3, valueWidth: 80) { "\($0) minutes" }
    private let lockSwitch = FormRadioGroup(x: 130, y: 268, width: 130, ["On", "Off"], selected: 1, vertical: false)
    private let lockTime = FormSlider(PixelRect(x: margin, y: 294, width: 472, height: 24), "Start Lock", range: ScreenSettings.timeoutRange,
                                      value: 30, valueWidth: 80) { "\($0) minutes" }

    private let savers: [SaverChoice]
    private var preview: SaverPreview!
    /// What XGetScreenSaver and the session had.
    private var old: (timeout: Int32, interval: Int32, blanking: Int32, exposures: Int32) = (0, 0, 0, 0)
    private var oldSettings = ScreenSettings.standard, oldRows = Set<Int>(), oldSaverTimeout = 0

    init(_ app: StyleApp) {
        let database = DesktopDatabase.load(environment: app.environment)
        savers = SaverChoice.list(variable: app.environment["DTSCREENSAVERLIST"], actions: database.actionNames) {
            database.exists($0) ? database.summary(of: $0) ?? database.label(of: $0) : nil
        }
        super.init(app, .screen, width: 500, height: 332, hasDefault: true)
        add(FormLabel(PixelRect(x: margin, y: 16, width: 110, height: 17), "Screen Saver:", bold: true))
        add(FormLabel(PixelRect(x: margin, y: 272, width: 110, height: 17), "Screen Lock:", bold: true))
        for control in [saverSwitch, list, saverTime, cycle, lockSwitch, lockTime] as [FormControl] { add(control) }
        saverSwitch.onChange = { [unowned self] in switched() }
        lockSwitch.onChange = { [unowned self] in switched() }
        list.onChange = { [unowned self] row in
            updateControls()
            // The one that was clicked, or another one if that is off now.
            if let row = list.selected.contains(row) ? row : list.selected.min() { start(row) }
        }
        preview = SaverPreview(app, database: database, parent: window, frame: Self.previewFrame)
    }

    private var current: ScreenSettings {
        get {
            ScreenSettings(saverMinutes: saverTime.value, lockMinutes: lockTime.value, cycleMinutes: cycle.value,
                           isSaverOn: saverSwitch.selected == 0, isLockOn: lockSwitch.selected == 0)
        }
        set {
            (saverTime.value, lockTime.value, cycle.value) = (newValue.saverMinutes, newValue.lockMinutes, newValue.cycleMinutes)
            saverSwitch.selected = newValue.isSaverOn ? 0 : 1
            lockSwitch.selected = newValue.isLockOn ? 0 : 1
            updateControls()
        }
    }

    private func updateControls() {
        let isOn = saverSwitch.selected == 0
        (list.isEnabled, saverTime.isEnabled) = (isOn, isOn)
        // One saver has nothing to change to.
        cycle.isEnabled = isOn && list.selected.count > 1
        lockTime.isEnabled = lockSwitch.selected == 0
    }

    private func switched() {
        updateControls()
        app.session.change(.saverTimeout) { $0.saverTimeout = current.saverTimeout }
        if current.isSaverOn { startPreview() } else { preview.stop() }
    }

    private func start(_ row: Int) { preview.start(savers[row].action) }
    private func startPreview() { if isShown, current.isSaverOn, let row = list.selected.min() { start(row) } }

    override func load() {
        var timeout: Int32 = 0, interval: Int32 = 0, blanking: Int32 = 0, exposures: Int32 = 0
        XGetScreenSaver(app.display, &timeout, &interval, &blanking, &exposures)
        old = (timeout, interval, blanking, exposures)
        let scales = (app.resource("timeoutScale").flatMap { Int($0) }, app.resource("lockoutScale").flatMap { Int($0) })
        oldRows = SaverChoice.rows(of: app.session.savers, in: savers)
        list.replace(savers.map(\.title), selected: oldRows)
        if let state = app.session.state {
            oldSettings = ScreenSettings(saver: state.saverTimeout, lock: state.lockTimeout, cycle: state.cycleTimeout, timeoutScale: scales.0,
                                         lockoutScale: scales.1)
            oldSaverTimeout = state.saverTimeout
        } else {
            // Without a session only the server's own blanking is left.
            oldSettings = ScreenSettings(saver: max(0, Int(old.timeout)), lock: 0, cycle: max(0, Int(old.interval)), timeoutScale: scales.0,
                                         lockoutScale: scales.1)
        }
        lockSwitch.isEnabled = app.session.state != nil
        current = oldSettings
    }

    override func show() {
        let wasShown = isShown
        super.show()
        if !wasShown { startPreview() }
    }
    override func hide() {
        preview.stop()
        super.hide()
    }

    override func restoreDefaults() {
        list.selected = SaverChoice.rows(of: [], in: savers)
        current = .standard
        startPreview()
    }

    override func restore() { app.session.change(.saverTimeout) { $0.saverTimeout = oldSaverTimeout } }

    override func apply() -> Bool {
        let settings = current
        guard settings != oldSettings || list.selected != oldRows else { return true }
        let dontPreferBlanking = 0
        app.session.set(.screen, settings.property(preferBlanking: dontPreferBlanking, allowExposures: Int(old.exposures)))
        app.session.change([.saverTimeout, .lockTimeout, .cycleTimeout]) {
            ($0.saverTimeout, $0.lockTimeout, $0.cycleTimeout) = (settings.saverTimeout, settings.lockTimeout, settings.cycleTimeout)
        }
        if !savers.isEmpty { app.session.savers = list.selected.sorted().map { savers[$0].action } }
        XSetScreenSaver(app.display, Int32(settings.serverTimeout), Int32(settings.cycleTimeout), Int32(dontPreferBlanking), old.exposures)
        app.add(resources: settings.scaleResources)
        return true
    }
}
