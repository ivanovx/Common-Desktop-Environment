// The session manager's side of the desktop message bus (C SmCommun.c
// StartMsgServer, handleSessionMgrRequest, ProcessSaveSessionMessage), on
// the D-Bus session bus through CDEBus.
//
// It handles the session requests other programs send (dtaction, the
// panel, dtstyle): Display_Lock, XSession_Exit, Resources_Reload and
// Save_Session, and announces saves with DtActivity_Beginning/_Began.
// When the session has no bus yet (no DBUS_SESSION_BUS_ADDRESS) it starts
// one, for itself and the programs it starts.

import CDESystemPaths
import CDEWork
import Foundation
import CDEBus
import enum DtSvcCore.ShortCommand

final class SessionMessaging {
    static let operations = ["Display_Lock", "XSession_Exit", "Resources_Reload", "Save_Session"]
        + MachinePower.allCases.map(\.operation)

    private var bus: DesktopBus?
    private let handler: (SessionRequest) -> Void
    /// False when the session bus could not be reached (C smGD.bmsDead).
    private(set) var isConnected = false
    /// The bus daemon this session started, if any.
    private var daemon: pid_t?

    init(handler: @escaping (SessionRequest) -> Void) {
        self.handler = handler
    }

    /// `StartMsgServer`: connects to the session bus and handles the
    /// session requests, and org.freedesktop.ScreenSaver.Lock as well.
    func start() {
        if ProcessInfo.processInfo.environment["DBUS_SESSION_BUS_ADDRESS"]?.isEmpty ?? true { startDaemon() }
        do {
            let bus = try DesktopBus()
            bus.onLost = { [weak self] in
                fputs("dtsession-swift: the session bus went away\n", stderr)
                self?.isConnected = false
            }
            try bus.handle(Self.operations) { [weak self] request in self?.handle(request) }
            // Other desktops' programs lock the screen this way.
            try? bus.serve(name: "org.freedesktop.ScreenSaver", interface: "org.freedesktop.ScreenSaver",
                           members: ["Lock"]) { [weak self] request in
                self?.handler(.lockDisplay)
                request.reply()
            }
            self.bus = bus
            isConnected = true
        } catch {
            fputs("dtsession-swift: could not use the session bus: \(error)\n", stderr)
        }
    }

    /// `handleSessionMgrRequest`.
    private func handle(_ request: BusRequest) {
        if let power = MachinePower(operation: request.member) {
            // Asking logind takes a moment.
            return BackgroundWork.run { [self] in
                guard Self.mayUse(power) else { return request.fail(MachinePower.needsPassword) }
                exitSession(request, power: power)
            }
        }
        switch request.member {
        case "Display_Lock":
            handler(.lockDisplay)
        case "XSession_Exit":
            return exitSession(request, power: nil)
        case "Resources_Reload":
            handler(.reloadResources)
        case "Save_Session":
            let arguments = request.arguments.map { (type: $0.type, value: $0.text) }
            if let save = SaveRequest(arguments: arguments) {
                handler(.saveSession(save))
            } else {
                fputs("dtsession-swift: Save_Session without a valid save_type; nothing saved\n", stderr)
                return request.fail("Save_Session needs a save_type")
            }
        default:
            return request.fail("Not handled here")
        }
        request.reply(request.arguments)
    }

    private func exitSession(_ request: BusRequest, power: MachinePower?) {
        let lock = NSLock()
        var answered = false
        handler(.exitSession(power: power, finish: { ended in
            lock.lock()
            defer { lock.unlock() }
            guard !answered else { return }
            answered = true
            if ended { request.reply() } else { request.fail("The session goes on.", canceled: true) }
        }))
    }

    /// Known before the session ends: afterwards nobody could type a password.
    private static func mayUse(_ power: MachinePower) -> Bool {
        if ProcessInfo.processInfo.environment[MachinePower.loginVariable] != nil { return true }
        let answer = power.permissionQuery.flatMap {
            ShortCommand.run($0[0], Array($0.dropFirst()), capture: true, quietErrors: true)?.text
        }
        return power.isAllowed(answer: answer)
    }

    /// DtActivity_Beginning / DtActivity_Began notices around a save.
    func announce(_ op: String) {
        guard isConnected else { return }
        bus?.notify(op)
    }

    func stop() {
        bus?.close()
        bus = nil
        isConnected = false
        if let daemon { kill(daemon, SIGTERM) }
        daemon = nil
    }

    /// `dbus-daemon --session --fork`: prints the address and its pid.
    private func startDaemon() {
        // Not Foundation's Process: see ShortCommand.
        guard let path = ShortCommand.find("dbus-daemon"),
              let result = ShortCommand.run(path, ["--session", "--fork", "--print-address=1", "--print-pid=1"],
                                            capture: true) else {
            fputs("dtsession-swift: could not start dbus-daemon\n", stderr)
            return
        }
        let lines = String(decoding: result.output, as: UTF8.self).split(separator: "\n").map(String.init)
        guard result.status ?? 0 == 0, let address = lines.first, !address.isEmpty else {
            fputs("dtsession-swift: dbus-daemon did not start\n", stderr)
            return
        }
        setenv("DBUS_SESSION_BUS_ADDRESS", address, 1)
        daemon = lines.dropFirst().first.flatMap { pid_t($0) }
    }
}
