import CSM
import EDSICE
import CICE
import Foundation

/// Owns the XSMP connection. libSM/libICE are only the transport boundary;
/// the window manager's save and shutdown policy remains in Swift.
final class SessionInterop {
    private var connection: SmcConn?
    private var callbackContext: Unmanaged<SessionCallbacks>?

    let fileDescriptor: Int32
    let clientIdentifier: String

    private init(connection: SmcConn,
                 callbackContext: Unmanaged<SessionCallbacks>, fileDescriptor: Int32,
                 clientIdentifier: String) {
        self.connection = connection
        self.callbackContext = callbackContext
        self.fileDescriptor = fileDescriptor
        self.clientIdentifier = clientIdentifier
    }

    static func connect(previousClientID: String? = nil,
                        onSave: @escaping () -> Bool,
                        onDie: @escaping () -> Void,
                        onSaveComplete: @escaping () -> Void = {},
                        onShutdownCancelled: @escaping () -> Void = {}) -> SessionInterop? {
        ICEErrorHandler.install()
        let callbacks = SessionCallbacks(save: onSave, die: onDie,
                                        saveComplete: onSaveComplete,
                                        shutdownCancelled: onShutdownCancelled)
        let retained = Unmanaged.passRetained(callbacks)
        let data = retained.toOpaque()

        var procs = SmcCallbacks()
        procs.save_yourself.callback = { connection, data, _, _, _, _ in
            guard let callbacks = SessionCallbacks.from(data) else { return }
            let success = callbacks.save()
            SmcSaveYourselfDone(connection, success ? 1 : 0)
        }
        procs.save_yourself.client_data = data
        procs.die.callback = { _, data in SessionCallbacks.from(data)?.die() }
        procs.die.client_data = data
        procs.save_complete.callback = { _, data in SessionCallbacks.from(data)?.saveComplete() }
        procs.save_complete.client_data = data
        procs.shutdown_cancelled.callback = { _, data in
            SessionCallbacks.from(data)?.shutdownCancelled()
        }
        procs.shutdown_cancelled.client_data = data
        let mask = UInt(SmcSaveYourselfProcMask | SmcDieProcMask |
                        SmcSaveCompleteProcMask | SmcShutdownCancelledProcMask)

        var error = [CChar](repeating: 0, count: 256)
        var clientID: UnsafeMutablePointer<CChar>?
        let open = { (previous: UnsafeMutablePointer<CChar>?) -> SmcConn? in
            SmcOpenConnection(nil, data, SmProtoMajor, SmProtoMinor, mask, &procs,
                              previous, &clientID, Int32(error.count), &error)
        }
        let opened: SmcConn?
        if let previousClientID {
            var previous = Array(previousClientID.utf8CString)
            opened = previous.withUnsafeMutableBufferPointer { open($0.baseAddress) }
        } else {
            opened = open(nil)
        }
        guard let connection = opened else {
            retained.release()
            let message = String(cString: error)
            if !message.isEmpty { fputs("dtwm: XSMP connection failed: \(message)\n", stderr) }
            return nil
        }
        let identifier = clientID.map { String(cString: $0) } ?? ""
        free(clientID)
        guard let ice = SmcGetIceConnection(connection) else {
            SmcCloseConnection(connection, 0, nil)
            retained.release()
            return nil
        }
        return SessionInterop(connection: connection, callbackContext: retained,
                              fileDescriptor: IceConnectionNumber(ice),
                              clientIdentifier: identifier)
    }

    @discardableResult
    func processMessages() -> Bool {
        guard let connection, let ice = SmcGetIceConnection(connection) else { return false }
        return eds_ice_process_messages_ok(ice) != 0
    }

    func close() {
        guard let connection else { return }
        self.connection = nil
        SmcCloseConnection(connection, 0, nil)
        callbackContext?.release()
        callbackContext = nil
    }

    deinit { close() }
}
