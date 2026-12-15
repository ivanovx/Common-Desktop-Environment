import Dispatch
import DtsessionXSMPBridge
import Foundation

private final class XSMPSessionCallbackContext {
    weak var owner: XSMPSessionServer?
    let onEvent: (Int32, UnsafeMutableRawPointer?, String?, Int32, Int32, Int32, Int32) -> Void

    init(onEvent: @escaping (Int32, UnsafeMutableRawPointer?, String?, Int32, Int32, Int32, Int32) -> Void) {
        self.onEvent = onEvent
    }
}

/// Swift owns the XSMP listener lifecycle and event policy. The small C bridge
/// only adapts libSM/libICE callback tables and opaque wire-level structures.
final class XSMPSessionServer {
    private let queue = DispatchQueue(label: "dtsession-swift.xsmp")
    private var handle: OpaquePointer?
    private var callbackContext: Unmanaged<XSMPSessionCallbackContext>?
    private var listenerSources: [DispatchSourceRead] = []
    private var connectionSources: [Int32: DispatchSourceRead] = [:]
    private(set) var networkIDs = ""
    private var isClosed = false

    init(onEvent: @escaping (Int32, UnsafeMutableRawPointer?, String?, Int32, Int32, Int32, Int32) -> Void) throws {
        let context = XSMPSessionCallbackContext(onEvent: onEvent)
        let retained = Unmanaged.passRetained(context)
        callbackContext = retained
        let callback: DtsessionXSMPCallback = { opaqueContext, event, client, value, first, second, third, fourth in
            guard let opaqueContext else { return }
            let context = Unmanaged<XSMPSessionCallbackContext>.fromOpaque(opaqueContext)
                .takeUnretainedValue()
            let text = value.map { String(cString: $0) }
            if event == Int32(DTSESSION_XSMP_ACCEPTED) {
                context.owner?.watchConnection(first)
            } else if event == Int32(DTSESSION_XSMP_CLOSED) {
                context.owner?.connectionClosed(first)
            } else if event == Int32(DTSESSION_XSMP_INTERACT_REQUEST) {
                context.owner?.grantInteractionFromCallback(client)
            }
            context.onEvent(event, client, text, first, second, third, fourth)
        }
        var networkBuffer = [CChar](repeating: 0, count: 8192)
        var errorBuffer = [CChar](repeating: 0, count: 512)
        let server = networkBuffer.withUnsafeMutableBufferPointer { network in
            errorBuffer.withUnsafeMutableBufferPointer { error in
                dtsession_xsmp_open(
                    callback,
                    retained.toOpaque(),
                    network.baseAddress,
                    network.count,
                    error.baseAddress,
                    error.count
                )
            }
        }
        guard let server else {
            retained.release()
            callbackContext = nil
            let message = errorBuffer.withUnsafeBufferPointer { buffer in
                buffer.baseAddress.map { String(cString: $0) } ?? "XSMP server initialization failed"
            }
            throw SessionError.usage(message)
        }
        handle = server
        context.owner = self
        networkIDs = networkBuffer.withUnsafeBufferPointer { buffer in
            buffer.baseAddress.map { String(cString: $0) } ?? ""
        }
        guard !networkIDs.isEmpty else {
            close()
            throw SessionError.usage("XSMP server did not provide ICE network IDs")
        }

        let listenerCount = Int(dtsession_xsmp_listener_count(server))
        for index in 0..<listenerCount {
            let fd = dtsession_xsmp_listener_fd(server, Int32(index))
            guard fd >= 0 else { continue }
            let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
            source.setEventHandler { [weak self] in self?.acceptConnection(on: fd) }
            source.resume()
            listenerSources.append(source)
        }
    }

    func startSave(saveType: Int32 = 1, shutdown: Bool = false,
                   interactStyle: Int32 = 2, fast: Bool = false) -> Bool {
        queue.sync {
            guard let handle, !isClosed else { return false }
            return dtsession_xsmp_start_save(
                handle, saveType, shutdown ? 1 : 0, interactStyle, fast ? 1 : 0
            ) != 0
        }
    }

    func tellClientsToExit() {
        queue.sync {
            guard let handle, !isClosed else { return }
            dtsession_xsmp_die(handle)
        }
    }

    var connectedClientCount: Int {
        queue.sync {
            guard let handle, !isClosed else { return 0 }
            return Int(dtsession_xsmp_client_count(handle))
        }
    }

    func close() {
        queue.sync {
            guard !isClosed else { return }
            isClosed = true
            for source in listenerSources { source.cancel() }
            for source in connectionSources.values { source.cancel() }
            listenerSources.removeAll()
            connectionSources.removeAll()
            if let handle {
                dtsession_xsmp_close(handle)
                self.handle = nil
            }
        }
        callbackContext?.release()
        callbackContext = nil
    }

    deinit { close() }

    private func acceptConnection(on listenerFD: Int32) {
        guard let handle, !isClosed else { return }
        let fd = dtsession_xsmp_accept(handle, listenerFD)
        guard fd >= 0 else {
            fputs("dtsession-swift: ICE listener could not accept an XSMP connection\n", stderr)
            return
        }
        watchConnection(fd)
    }

    fileprivate func watchConnection(_ fd: Int32) {
        guard fd >= 0, !isClosed, connectionSources[fd] == nil else { return }
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler { [weak self] in self?.processConnection(fd) }
        connectionSources[fd] = source
        source.resume()
    }

    private func processConnection(_ fd: Int32) {
        guard let handle, !isClosed else { return }
        guard dtsession_xsmp_process(handle, fd) != 0 else {
            connectionSources.removeValue(forKey: fd)?.cancel()
            fputs("dtsession-swift: XSMP client connection closed or failed\n", stderr)
            return
        }
    }

    fileprivate func grantInteractionFromCallback(_ client: UnsafeMutableRawPointer?) {
        guard let handle, !isClosed, let client else { return }
        dtsession_xsmp_interact(handle, client)
    }

    fileprivate func connectionClosed(_ fd: Int32) {
        guard fd >= 0 else { return }
        connectionSources.removeValue(forKey: fd)?.cancel()
    }
}
