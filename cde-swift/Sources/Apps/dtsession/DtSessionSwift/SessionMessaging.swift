// The session manager's side of the desktop message bus (C SmCommun.c
// StartMsgServer, handleSessionMgrRequest, ProcessSaveSessionMessage), on
// the D-Bus session bus through CDEBus.
//
// It handles the session requests other programs send (dtaction, the
// panel, dtstyle): Display_Lock, XSession_Exit, Resources_Reload and
// Save_Session, and announces saves with DtActivity_Beginning/_Began.
// When the session has no bus yet (no DBUS_SESSION_BUS_ADDRESS) it starts
// one, for itself and the programs it starts.

import Dispatch
import Foundation
import CDEBus

enum SessionRequest {
    case lockDisplay
    /// The reply waits for the outcome: `finish(true)` once the session
    /// ends, `finish(false)` when the logout was cancelled.
    case exitSession(finish: (Bool) -> Void)
    case reloadResources
    case saveSession(SaveRequest)
}

/// The arguments of Save_Session (vtype names as in C).
struct SaveRequest: Equatable {
    /// SmSaveGlobal 0, SmSaveLocal 1, SmSaveBoth 2.
    var saveType: Int32
    var shutdown = false
    /// SmInteractStyleNone 0, Errors 1, Any 2.
    var interactStyle: Int32 = 2
    var fast = false
    var global = true
    var numSessionsBackedup: Int?

    /// nil when save_type is missing or unknown; C posts an error dialog.
    init?(arguments: [(type: String, value: String)]) {
        var type: Int32?
        for (name, value) in arguments {
            switch name {
            case "save_type":
                switch value {
                case "Local": type = 1
                case "Global": type = 0
                case "Both": type = 2
                default: return nil
                }
            case "shutdown": shutdown = value == "True" ? true : value == "False" ? false : shutdown
            case "interact_style":
                if value == "None" { interactStyle = 0 } else if value == "Errors" { interactStyle = 1 }
            case "fast": fast = value == "True" ? true : value == "False" ? false : fast
            case "global": global = value == "True" ? true : value == "False" ? false : global
            case "num_sessions_backedup":
                if let count = Int(value), count > 0 { numSessionsBackedup = count }
            default:
                fputs("dtsession-swift: Save_Session has the unknown argument '\(name)'\n", stderr)
            }
        }
        guard let type else { return nil }
        saveType = type
    }
}

final class SessionMessaging {
    static let operations = ["Display_Lock", "XSession_Exit", "Resources_Reload", "Save_Session"]

    private let queue = DispatchQueue(label: "dtsession-swift.bus")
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
            let bus = try DesktopBus(queue: queue)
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
        switch request.member {
        case "Display_Lock":
            handler(.lockDisplay)
        case "XSession_Exit":
            let lock = NSLock()
            var answered = false
            handler(.exitSession(finish: { ended in
                lock.lock()
                defer { lock.unlock() }
                guard !answered else { return }
                answered = true
                if ended { request.reply() } else { request.fail("The session goes on.", canceled: true) }
            }))
            return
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
        let out = Pipe()
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["dbus-daemon", "--session", "--fork", "--print-address=1", "--print-pid=1"]
        process.standardOutput = out
        do { try process.run() } catch {
            fputs("dtsession-swift: could not start dbus-daemon: \(error)\n", stderr)
            return
        }
        let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        let lines = text.split(separator: "\n").map(String.init)
        guard process.terminationStatus == 0, let address = lines.first, !address.isEmpty else {
            fputs("dtsession-swift: dbus-daemon did not start\n", stderr)
            return
        }
        setenv("DBUS_SESSION_BUS_ADDRESS", address, 1)
        daemon = lines.dropFirst().first.flatMap { pid_t($0) }
    }
}
