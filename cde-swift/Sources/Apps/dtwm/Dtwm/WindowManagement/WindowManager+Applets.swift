import CX11
import DtPanelCore
import Foundation
import MotifControls
import MotifDesktop
import MotifX11

// The applets of the built-in front panel: their host (commands, settings,
// repaint), the keyboard through XKB, their refresh timer and the settings
// menu on the right mouse button.
extension WindowManager {
    private enum Xkb {
        static let useCoreKeyboard: UInt32 = 0x0100
        static let newKeyboardNotify: Int32 = 0
        static let stateNotify: Int32 = 2
        static let newKeyboardNotifyMask: UInt32 = 1 << 0
        static let stateNotifyMask: UInt32 = 1 << 2
        static let groupStateMask: UInt = 1 << 4
    }

    func setupAppletTray(for panel: FrontPanel) {
        let mailbox = mailbox
        let host = AppletHost(
            settings: AppletSettings(),
            execute: { argv, completion in
                DispatchQueue.global(qos: .utility).async {
                    let output = Self.capture(argv)
                    guard let completion else { return }
                    mailbox.post { completion(output) }
                }
            },
            spawn: { [weak self] argv in
                if let error = DesktopLauncher.run(argv) {
                    self?.report("cannot start \(argv.joined(separator: " ")): \(error)")
                }
            },
            changed: { [weak self] in self?.appletsChanged() },
            report: { [weak self] message in self?.report(message) },
            openControlPanel: { [weak self] page in self?.openControlPanel(page) }
        )
        startDesktopBus()
        host.settings.onSave = { [weak self] in self?.announceAppletSettings() }
        let tray = AppletTray(host: host, keyboard: initializeKeyboard())
        appletTray = tray
        panel.tray = tray
        scheduleAppletRefresh()
    }

    /// Another program (the Control Panel) changed the applet settings:
    /// the tray starts again from the file, and the keyboard takes the
    /// languages saved there.
    func reloadApplets() {
        guard let frontPanel else { return }
        closeAppletMenu()
        setupAppletTray(for: frontPanel)
        appletsChanged()
    }

    /// Something an applet shows changed, or its settings did.
    private func appletsChanged() {
        frontPanel?.render()
        scheduleClock()
        scheduleAppletRefresh()
    }

    private func scheduleAppletRefresh() {
        guard let interval = appletTray?.refreshInterval else {
            scheduler.cancel("applets")
            return
        }
        scheduler.schedule("applets", after: interval, repeating: true) { [unowned self] in
            if appletTray?.refreshDue() == true { frontPanel?.render() }
        }
    }

    /// Runs `argv` and returns its standard output (worker thread).
    private static func capture(_ argv: [String]) -> String {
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

    // MARK: XKB

    /// The keyboard group and layouts, and events when they change.
    private func initializeKeyboard() -> KeyboardBackend? {
        var opcode: Int32 = 0, eventBase: Int32 = 0, errorBase: Int32 = 0
        var major: Int32 = 1, minor: Int32 = 0
        guard XkbQueryExtension(display, &opcode, &eventBase, &errorBase, &major, &minor) != 0 else { return nil }
        xkbEventBase = eventBase
        _ = XkbSelectEvents(display, Xkb.useCoreKeyboard, Xkb.newKeyboardNotifyMask, Xkb.newKeyboardNotifyMask)
        _ = XkbSelectEventDetails(display, Xkb.useCoreKeyboard, UInt32(Xkb.stateNotify),
                                  Xkb.groupStateMask, Xkb.groupStateMask)
        let display = display
        let root = root
        return KeyboardBackend(
            group: {
                var state = XkbStateRec()
                guard XkbGetState(display, Xkb.useCoreKeyboard, &state) == 0 else { return 0 }
                return Int(state.group)
            },
            lockGroup: { group in
                _ = XkbLockGroup(display, Xkb.useCoreKeyboard, UInt32(group))
                XFlush(display)
            },
            setup: { KeyboardSetup(rulesNames: Self.rulesNames(display: display, root: root)) }
        )
    }

    /// `_XKB_RULES_NAMES` of the root window: rules, model, layout, variant, options.
    private static func rulesNames(display: OpaquePointer, root: Window) -> [String] {
        let property = XInternAtom(display, "_XKB_RULES_NAMES", 0)
        var type: Atom = 0
        var format: Int32 = 0
        var count: UInt = 0
        var remaining: UInt = 0
        var data: UnsafeMutablePointer<UInt8>?
        let status = XGetWindowProperty(display, root, property, 0, 1024, 0, Atom(31) /* STRING */,
                                        &type, &format, &count, &remaining, &data)
        defer { if let data { XFree(data) } }
        guard status == 0, format == 8, let data else { return [] }
        let bytes = Array(UnsafeBufferPointer(start: data, count: Int(count)))
        return bytes.split(separator: 0, omittingEmptySubsequences: false).map { String(decoding: $0, as: UTF8.self) }
    }

    /// An XKB event: the group or the whole keyboard changed.
    func processKeyboardEvent(_ event: inout XEvent) -> Bool {
        guard xkbEventBase >= 0, event.type == xkbEventBase else { return false }
        let kind = withUnsafePointer(to: &event) {
            $0.withMemoryRebound(to: XkbAnyEvent.self, capacity: 1) { $0.pointee.xkb_type }
        }
        guard let keyboard = appletTray?.keyboard else { return true }
        if kind == Xkb.newKeyboardNotify {
            keyboard.reloadSetup()
        } else if kind == Xkb.stateNotify, keyboard.refresh() {
            frontPanel?.render()
        }
        return true
    }

    // MARK: input

    /// A button on an applet: 1 acts, 3 opens its settings, the wheel scrolls.
    func handleAppletButton(_ id: String, _ event: XButtonEvent) {
        guard let tray = appletTray, let applet = tray.applet(id) else { return }
        switch event.button {
        case 1:
            applet.activate()
            frontPanel?.render()
        case 3:
            openAppletMenu(tray.menu(for: applet), x: frontPanel?.appletFrame(id)?.x ?? Int(event.x_root),
                           time: event.time)
        case 4, 5:
            if applet.scroll(up: event.button == 4) { frontPanel?.render() }
        default:
            break
        }
    }

    /// The right button on the empty part of the panel.
    func openPanelMenu(_ event: XButtonEvent) {
        guard let tray = appletTray else { return }
        openAppletMenu(tray.panelMenu(), x: Int(event.x_root), time: event.time)
    }

    private func openAppletMenu(_ items: [AppletMenuItem], x: Int, time: Time) {
        closeAppletMenu()
        closeLaunchMenu()
        closePopupMenu()
        guard let frontPanel else { return }
        var actions: [() -> Void] = []
        func entries(_ items: [AppletMenuItem]) -> [CascadeMenuEntry] {
            items.map { item in
                if item.isSeparator { return .separator() }
                if let children = item.children {
                    return CascadeMenuEntry(label: item.label, kind: .submenu(entries(children)), isEnabled: item.enabled)
                }
                var tag = -1
                if let action = item.action {
                    actions.append(action)
                    tag = actions.count - 1
                }
                return CascadeMenuEntry(label: item.label, tag: tag, isEnabled: item.enabled && item.action != nil,
                                        isChecked: item.checked)
            }
        }
        let menu = CascadeMenu(
            blitter: blitter, root: root, router: router, entries: entries(items),
            screenWidth: Int(XDisplayWidth(display, screen)), screenHeight: Int(XDisplayHeight(display, screen))
        )
        appletMenu = menu
        appletMenuActions = actions
        let bottom = Int(XDisplayHeight(display, screen)) - frontPanel.height
        if !menu.open(x: x, bottom: bottom, time: time) {
            report("cannot grab the pointer for the applet menu")
            closeAppletMenu()
        }
    }

    func closeAppletMenu() {
        appletMenu?.close()
        appletMenu = nil
        appletMenuActions = []
    }

    /// Input while the applet menu holds the grab.
    func handleAppletMenuEvent(_ event: inout XEvent) -> Bool {
        guard let menu = appletMenu, let (outcome, _) = cascadeInput(menu, &event) else { return false }
        switch outcome {
        case .none:
            break
        case .close:
            closeAppletMenu()
        case .activate(let entry):
            let action = appletMenuActions.indices.contains(entry.tag) ? appletMenuActions[entry.tag] : nil
            closeAppletMenu()
            action?()
            frontPanel?.render()
        }
        return true
    }
}
