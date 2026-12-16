import Dispatch
import DtsessionXSMPBridge
import Foundation

struct XSMPPropertySnapshot {
    let name: String
    let type: String
    let values: [Data]
}

struct XSMPClientSnapshot {
    let clientID: String
    let clientHost: String
    let properties: [XSMPPropertySnapshot]

    func property(_ name: String) -> XSMPPropertySnapshot? {
        properties.first { $0.name == name }
    }
}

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
    private let queueKey = DispatchSpecificKey<UInt8>()
    private var handle: OpaquePointer?
    private var callbackContext: Unmanaged<XSMPSessionCallbackContext>?
    private var listenerSources: [DispatchSourceRead] = []
    private var connectionSources: [Int32: DispatchSourceRead] = [:]
    private(set) var networkIDs = ""
    private var isClosed = false

    init(onEvent: @escaping (Int32, UnsafeMutableRawPointer?, String?, Int32, Int32, Int32, Int32) -> Void) throws {
        queue.setSpecific(key: queueKey, value: 1)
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
        onQueue {
            guard let handle, !isClosed else { return 0 }
            return Int(dtsession_xsmp_client_count(handle))
        }
    }

    func clientSnapshots() -> [XSMPClientSnapshot] {
        onQueue {
            guard let handle, !isClosed else { return [] }
            let count = Int(dtsession_xsmp_client_count(handle))
            return (0..<count).compactMap { clientIndex in
                var clientID = [CChar](repeating: 0, count: 4096)
                var clientHost = [CChar](repeating: 0, count: 1024)
                var propertyCount: Int32 = 0
                let infoOK = clientID.withUnsafeMutableBufferPointer { idBuffer in
                    clientHost.withUnsafeMutableBufferPointer { hostBuffer in
                        dtsession_xsmp_client_info(
                            handle, Int32(clientIndex), idBuffer.baseAddress, idBuffer.count,
                            hostBuffer.baseAddress, hostBuffer.count, &propertyCount
                        )
                    }
                }
                guard infoOK != 0 else { return nil }
                var properties: [XSMPPropertySnapshot] = []
                for propertyIndex in 0..<Int(propertyCount) {
                    var name = [CChar](repeating: 0, count: 256)
                    var type = [CChar](repeating: 0, count: 256)
                    var valueCount: Int32 = 0
                    let propertyOK = name.withUnsafeMutableBufferPointer { nameBuffer in
                        type.withUnsafeMutableBufferPointer { typeBuffer in
                            dtsession_xsmp_property_info(
                                handle, Int32(clientIndex), Int32(propertyIndex),
                                nameBuffer.baseAddress, nameBuffer.count,
                                typeBuffer.baseAddress, typeBuffer.count, &valueCount
                            )
                        }
                    }
                    guard propertyOK != 0 else { continue }
                    var values: [Data] = []
                    for valueIndex in 0..<Int(valueCount) {
                        var length = 0
                        guard dtsession_xsmp_property_value(
                            handle, Int32(clientIndex), Int32(propertyIndex),
                            Int32(valueIndex), nil, 0, &length
                        ) != 0 else { continue }
                        var bytes = [UInt8](repeating: 0, count: length)
                        let copied = bytes.withUnsafeMutableBytes { buffer in
                            dtsession_xsmp_property_value(
                                handle, Int32(clientIndex), Int32(propertyIndex),
                                Int32(valueIndex), buffer.baseAddress, buffer.count, &length
                            )
                        }
                        if copied != 0 { values.append(Data(bytes)) }
                    }
                    properties.append(XSMPPropertySnapshot(
                        name: string(from: name), type: string(from: type), values: values
                    ))
                }
                return XSMPClientSnapshot(
                    clientID: string(from: clientID),
                    clientHost: string(from: clientHost),
                    properties: properties
                )
            }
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

    private func onQueue<T>(_ body: () -> T) -> T {
        if DispatchQueue.getSpecific(key: queueKey) != nil { return body() }
        return queue.sync(execute: body)
    }

    private func string(from buffer: [CChar]) -> String {
        buffer.withUnsafeBufferPointer { pointer in
            guard let baseAddress = pointer.baseAddress else { return "" }
            return String(cString: baseAddress)
        }
    }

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
