import CDEVersion
import Dispatch
import DtsessionICE
import DtsessionSM
import Foundation
#if canImport(Glibc)
import Glibc
#endif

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

/// What the XSMP server reports to the session manager.
enum XSMPEvent: Int32 {
    case accepted = 1
    case registered
    case saveRequest
    case saveDone
    case phase2Request
    case interactRequest
    case interactDone
    case closed
    case propertiesChanged
    case shutdownCancelled
}

/// One XSMP client: its libSM connection and the properties it has set.
final class XSMPClient {
    unowned let server: XSMPSessionServer
    var sms: SmsConn?
    var ice: IceConn?
    var clientID: String?
    var active = false
    var saveDone = false
    var phase2Requested = false
    var properties: [XSMPPropertySnapshot] = []

    init(server: XSMPSessionServer, sms: SmsConn?) {
        self.server = server
        self.sms = sms
        ice = sms.flatMap { SmsGetIceConnection($0) }
    }

    var opaque: UnsafeMutableRawPointer { Unmanaged.passUnretained(self).toOpaque() }

    static func from(_ data: SmPointer?) -> XSMPClient? {
        data.map { Unmanaged<XSMPClient>.fromOpaque($0).takeUnretainedValue() }
    }
}

// libICE's default IO error handler calls exit(): one client that drops its
// connection would take the whole session down. As in C dtsession
// (InstallIOErrorHandler in SmXSMP.c), chain to a previous non-default handler
// only; the broken connection itself is closed when IceProcessMessages fails.
private var previousIOErrorHandler: IceIOErrorHandler?
private var ioErrorHandlerInstalled = false

private func installIOErrorHandler() {
    guard !ioErrorHandlerInstalled else { return }
    ioErrorHandlerInstalled = true
    previousIOErrorHandler = IceSetIOErrorHandler(nil)
    let defaultHandler = IceSetIOErrorHandler { ice in previousIOErrorHandler?(ice) }
    if let previous = previousIOErrorHandler, let defaultHandler,
       unsafeBitCast(previous, to: UnsafeRawPointer.self) ==
        unsafeBitCast(defaultHandler, to: UnsafeRawPointer.self) {
        previousIOErrorHandler = nil
    }
}

let cookieLength: Int32 = 16
/// The empty protocol data of this server's .ICEauthority entries.
let emptyProtocolData = strdup("")

func text(_ pointer: UnsafePointer<CChar>?) -> String {
    pointer.map { String(cString: $0) } ?? ""
}

/// The XSMP session manager side: ICE listeners with MIT-MAGIC-COOKIE-1
/// authentication, the libSM callback table and the save/shutdown protocol.
/// Swift owns all of it; libSM and libICE are only the wire protocol.
final class XSMPSessionServer {
    private let queue = DispatchQueue(label: "dtsession-swift.xsmp")
    private let queueKey = DispatchSpecificKey<UInt8>()
    let onEvent: (Int32, UnsafeMutableRawPointer?, String?, Int32, Int32, Int32, Int32) -> Void
    var listeners: UnsafeMutablePointer<IceListenObj?>?
    var listenerCount: Int32 = 0
    var authEntries: UnsafeMutablePointer<IceAuthDataEntry>?
    var authCount = 0
    var clients: [XSMPClient] = []
    private var iceConnections: [Int32: IceConn?] = [:]
    private var listenerSources: [DispatchSourceRead] = []
    private var connectionSources: [Int32: DispatchSourceRead] = [:]
    private(set) var networkIDs = ""
    private var isOpen = false
    private var isClosed = false

    var saveInProgress = false
    var saveShutdown = false
    var saveFailed = false
    var saveCancelled = false

    init(onEvent: @escaping (Int32, UnsafeMutableRawPointer?, String?, Int32, Int32, Int32, Int32) -> Void) throws {
        self.onEvent = onEvent
        queue.setSpecific(key: queueKey, value: 1)
        installIOErrorHandler()

        var error = [CChar](repeating: 0, count: 256)
        let newClient: SmsNewClientProc = { sms, managerData, maskReturn, callbacks, failureReturn in
            guard let managerData else { return 0 }
            let server = Unmanaged<XSMPSessionServer>.fromOpaque(managerData).takeUnretainedValue()
            return server.accept(sms: sms, mask: maskReturn, callbacks: callbacks) ? 1 : 0
        }
        guard SmsInitialize("CDE", CDEVersion.string, newClient,
                            Unmanaged.passUnretained(self).toOpaque(), { _ in 0 },
                            Int32(error.count), &error) != 0 else {
            throw SessionError.usage(failure(error))
        }
        isOpen = true
        guard IceListenForConnections(&listenerCount, &listeners, Int32(error.count), &error) != 0 else {
            if let listeners { IceFreeListenObjs(listenerCount, listeners) }
            listeners = nil
            isOpen = false
            throw SessionError.usage(failure(error))
        }
        guard initializeAuthentication() else {
            close()
            throw SessionError.usage("could not install ICE/XSMP MIT-MAGIC-COOKIE authentication")
        }
        if let ids = IceComposeNetworkIdList(listenerCount, listeners) {
            networkIDs = String(cString: ids)
            free(ids)
        }
        guard !networkIDs.isEmpty else {
            close()
            throw SessionError.usage("XSMP server did not provide ICE network IDs")
        }

        for index in 0..<Int(listenerCount) {
            guard let listener = listeners?[index] else { continue }
            let fd = IceGetListenConnectionNumber(listener)
            guard fd >= 0 else { continue }
            let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
            source.setEventHandler { [weak self] in self?.acceptConnection(on: fd) }
            source.resume()
            listenerSources.append(source)
        }
    }

    // MARK: Session manager requests

    func startSave(saveType: Int32 = 1, shutdown: Bool = false,
                   interactStyle: Int32 = 2, fast: Bool = false) -> Bool {
        onQueue {
            guard isOpen, !isClosed else { return false }
            return beginSave(saveType: saveType, shutdown: shutdown,
                             interactStyle: interactStyle, fast: fast)
        }
    }

    func tellClientsToExit() {
        onQueue {
            guard isOpen, !isClosed else { return }
            for client in clients where client.active { if let sms = client.sms { SmsDie(sms) } }
        }
    }

    var connectedClientCount: Int {
        onQueue { isClosed ? 0 : clients.filter(\.active).count }
    }

    func clientSnapshots() -> [XSMPClientSnapshot] {
        onQueue {
            guard !isClosed else { return [] }
            return clients.filter(\.active).map { client in
                // libSM returns a copy of the host name for the caller to keep.
                var host = ""
                if let sms = client.sms, let name = SmsClientHostName(sms) {
                    host = String(cString: name)
                    free(name)
                }
                return XSMPClientSnapshot(clientID: client.clientID ?? "", clientHost: host,
                                          properties: client.properties)
            }
        }
    }

    func close() {
        onQueue {
            guard !isClosed else { return }
            isClosed = true
            for source in listenerSources { source.cancel() }
            for source in connectionSources.values { source.cancel() }
            listenerSources.removeAll()
            connectionSources.removeAll()
            for client in clients {
                if let sms = client.sms { SmsCleanUp(sms) }
                if let ice = client.ice {
                    forget(ice)
                    IceSetShutdownNegotiation(ice, 0)
                    IceCloseConnection(ice)
                }
            }
            clients.removeAll()
            for case let ice? in iceConnections.values { IceCloseConnection(ice) }
            iceConnections.removeAll()
            if let listeners { IceFreeListenObjs(listenerCount, listeners) }
            listeners = nil
            if let authEntries {
                _ = writeAuthFile(restore: true)
                IceSetPaAuthData(0, nil)
                for index in 0..<authCount {
                    free(authEntries[index].network_id)
                    free(authEntries[index].protocol_name)
                    free(authEntries[index].auth_name)
                    free(authEntries[index].auth_data)
                }
                authEntries.deallocate()
                self.authEntries = nil
            }
            isOpen = false
        }
    }

    deinit { close() }

    // MARK: Connections

    private func onQueue<T>(_ body: () -> T) -> T {
        if DispatchQueue.getSpecific(key: queueKey) != nil { return body() }
        return queue.sync(execute: body)
    }

    private func failure(_ error: [CChar]) -> String {
        let message = String(cString: error)
        return message.isEmpty ? "XSMP initialization failed" : message
    }

    private func acceptConnection(on listenerFD: Int32) {
        guard isOpen, !isClosed, let listeners else { return }
        for index in 0..<Int(listenerCount) {
            guard let listener = listeners[index],
                  IceGetListenConnectionNumber(listener) == listenerFD else { continue }
            guard let ice = dtsession_ice_accept(listener) else {
                break
            }
            let fd = IceConnectionNumber(ice)
            iceConnections[fd] = ice
            watchConnection(fd)
            return
        }
        fputs("dtsession-swift: ICE listener could not accept an XSMP connection\n", stderr)
    }

    private func watchConnection(_ fd: Int32) {
        guard fd >= 0, !isClosed, connectionSources[fd] == nil else { return }
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler { [weak self] in self?.processConnection(fd) }
        connectionSources[fd] = source
        source.resume()
    }

    private func connectionClosed(_ fd: Int32) {
        guard fd >= 0 else { return }
        connectionSources.removeValue(forKey: fd)?.cancel()
    }

    /// The connection no longer belongs to the server's list.
    func forget(_ ice: IceConn) {
        for (fd, value) in iceConnections where value == ice { iceConnections[fd] = .some(nil) }
    }

    private func processConnection(_ fd: Int32) {
        guard isOpen, !isClosed else { return }
        if process(fd) { return }
        connectionSources.removeValue(forKey: fd)?.cancel()
        fputs("dtsession-swift: XSMP client connection closed or failed\n", stderr)
    }

    private func process(_ fd: Int32) -> Bool {
        guard let entry = iceConnections[fd] else { return false }
        guard let ice = entry else {
            iceConnections.removeValue(forKey: fd)
            return false
        }
        let succeeded = dtsession_ice_process_messages_ok(ice) != 0
        guard let current = iceConnections[fd] else { return false }
        if succeeded, current != nil { return true }
        iceConnections.removeValue(forKey: fd)
        guard let failed = current else { return false }
        for client in clients where client.ice == failed {
            client.active = false
            client.ice = nil
            if let sms = client.sms { SmsCleanUp(sms) }
            client.sms = nil
            client.saveDone = true
            notify(.closed, client, first: fd)
        }
        IceCloseConnection(failed)
        progressSave()
        return false
    }

    func notify(_ event: XSMPEvent, _ client: XSMPClient?, _ value: String? = nil,
                        first: Int32 = 0, second: Int32 = 0, third: Int32 = 0, fourth: Int32 = 0) {
        switch event {
        case .accepted: watchConnection(first)
        case .closed: connectionClosed(first)
        case .interactRequest:
            if !isClosed, let client, client.active, let sms = client.sms { SmsInteract(sms) }
        default: break
        }
        onEvent(event.rawValue, client?.opaque, value, first, second, third, fourth)
    }

}
