import CSMBridge
import CICE
import Foundation

private final class SessionCallbacks {
    let save: () -> Bool
    let die: () -> Void
    let saveComplete: () -> Void
    let shutdownCancelled: () -> Void

    init(save: @escaping () -> Bool, die: @escaping () -> Void,
         saveComplete: @escaping () -> Void, shutdownCancelled: @escaping () -> Void) {
        self.save = save
        self.die = die
        self.saveComplete = saveComplete
        self.shutdownCancelled = shutdownCancelled
    }
}

private let sessionEventCallback: DtwmSMEventCallback = { opaqueContext, event, connection in
    guard let opaqueContext else { return }
    let callbacks = Unmanaged<SessionCallbacks>.fromOpaque(opaqueContext).takeUnretainedValue()
    switch event {
    case Int32(DTWM_SM_SAVE_YOURSELF):
        let success = callbacks.save()
        if let connection { dtwm_sm_save_yourself_done(connection, success ? 1 : 0) }
    case Int32(DTWM_SM_DIE):
        callbacks.die()
    case Int32(DTWM_SM_SAVE_COMPLETE):
        callbacks.saveComplete()
    case Int32(DTWM_SM_SHUTDOWN_CANCELLED):
        callbacks.shutdownCancelled()
    default:
        break
    }
}

/// Owns the XSMP connection. libSM/libICE are only the transport boundary;
/// the window manager's save and shutdown policy remains in Swift.
final class SessionInterop {
    private var handle: UnsafeMutableRawPointer?
    private var callbackContext: Unmanaged<SessionCallbacks>?

    let fileDescriptor: Int32
    let clientIdentifier: String

    private init(handle: UnsafeMutableRawPointer,
                 callbackContext: Unmanaged<SessionCallbacks>, fileDescriptor: Int32,
                 clientIdentifier: String) {
        self.handle = handle
        self.callbackContext = callbackContext
        self.fileDescriptor = fileDescriptor
        self.clientIdentifier = clientIdentifier
    }

    static func connect(previousClientID: String? = nil,
                        onSave: @escaping () -> Bool,
                        onDie: @escaping () -> Void,
                        onSaveComplete: @escaping () -> Void = {},
                        onShutdownCancelled: @escaping () -> Void = {}) -> SessionInterop? {
        let callbacks = SessionCallbacks(save: onSave, die: onDie,
                                        saveComplete: onSaveComplete,
                                        shutdownCancelled: onShutdownCancelled)
        let retained = Unmanaged.passRetained(callbacks)
        var error = [CChar](repeating: 0, count: 256)
        let pointer = previousClientID?.withCString { previous in
            dtwm_sm_open(previous, sessionEventCallback, retained.toOpaque(), &error, error.count)
        } ?? dtwm_sm_open(nil, sessionEventCallback, retained.toOpaque(), &error, error.count)
        guard let pointer else {
            retained.release()
            let message = String(cString: error)
            if !message.isEmpty { fputs("dtwm: XSMP connection failed: \(message)\n", stderr) }
            return nil
        }
        let fd = dtwm_sm_connection_fd(pointer)
        guard fd >= 0 else {
            dtwm_sm_close(pointer)
            retained.release()
            return nil
        }
        let identifier = dtwm_sm_client_id(pointer).map(String.init(cString:)) ?? ""
        return SessionInterop(handle: pointer, callbackContext: retained,
                              fileDescriptor: fd, clientIdentifier: identifier)
    }

    @discardableResult
    func processMessages() -> Bool {
        guard let handle else { return false }
        return dtwm_sm_process_messages(handle) == Int32(IceProcessMessagesSuccess)
    }

    func saveYourselfDone(success: Bool) {
        if let handle { dtwm_sm_save_yourself_done(handle, success ? 1 : 0) }
    }

    func close() {
        guard let handle else { return }
        self.handle = nil
        dtwm_sm_close(handle)
        callbackContext?.release()
        callbackContext = nil
    }

    deinit { close() }
}
