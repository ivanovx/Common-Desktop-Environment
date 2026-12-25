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
private final class XSMPClient {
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

private let cookieLength: Int32 = 16
/// The empty protocol data of this server's .ICEauthority entries.
private let emptyProtocolData = strdup("")

private func text(_ pointer: UnsafePointer<CChar>?) -> String {
    pointer.map { String(cString: $0) } ?? ""
}

/// The XSMP session manager side: ICE listeners with MIT-MAGIC-COOKIE-1
/// authentication, the libSM callback table and the save/shutdown protocol.
/// Swift owns all of it; libSM and libICE are only the wire protocol.
final class XSMPSessionServer {
    private let queue = DispatchQueue(label: "dtsession-swift.xsmp")
    private let queueKey = DispatchSpecificKey<UInt8>()
    private let onEvent: (Int32, UnsafeMutableRawPointer?, String?, Int32, Int32, Int32, Int32) -> Void
    private var listeners: UnsafeMutablePointer<IceListenObj?>?
    private var listenerCount: Int32 = 0
    private var authEntries: UnsafeMutablePointer<IceAuthDataEntry>?
    private var authCount = 0
    private var clients: [XSMPClient] = []
    private var iceConnections: [Int32: IceConn?] = [:]
    private var listenerSources: [DispatchSourceRead] = []
    private var connectionSources: [Int32: DispatchSourceRead] = [:]
    private(set) var networkIDs = ""
    private var isOpen = false
    private var isClosed = false

    private var saveInProgress = false
    private var saveShutdown = false
    private var saveFailed = false
    private var saveCancelled = false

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
            var status = IceAcceptSuccess
            guard let ice = IceAcceptConnection(listener, &status), status == IceAcceptSuccess else {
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
    private func forget(_ ice: IceConn) {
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
        let status = IceProcessMessages(ice, nil, nil)
        guard let current = iceConnections[fd] else { return false }
        if status == IceProcessMessagesSuccess, current != nil { return true }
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

    private func notify(_ event: XSMPEvent, _ client: XSMPClient?, _ value: String? = nil,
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

    // MARK: Authentication

    private func initializeAuthentication() -> Bool {
        guard let listeners else { return false }
        let count = Int(listenerCount) * 2
        let entries = UnsafeMutablePointer<IceAuthDataEntry>.allocate(capacity: max(count, 1))
        entries.initialize(repeating: IceAuthDataEntry(), count: max(count, 1))
        authEntries = entries
        authCount = count
        for index in 0..<Int(listenerCount) {
            guard let listener = listeners[index],
                  let networkID = IceGetListenConnectionString(listener) else { return false }
            defer { free(networkID) }
            for (offset, protocolName) in ["ICE", "XSMP"].enumerated() {
                entries[index * 2 + offset] = IceAuthDataEntry(
                    protocol_name: strdup(protocolName),
                    network_id: strdup(networkID),
                    auth_name: strdup("MIT-MAGIC-COOKIE-1"),
                    auth_data_length: UInt16(cookieLength),
                    auth_data: IceGenerateMagicCookie(cookieLength)
                )
                let entry = entries[index * 2 + offset]
                guard entry.network_id != nil, entry.protocol_name != nil,
                      entry.auth_name != nil, entry.auth_data != nil else { return false }
            }
            IceSetHostBasedAuthProc(listener) { _ in 0 }
        }
        guard writeAuthFile(restore: false) else { return false }
        IceSetPaAuthData(Int32(count), entries)
        return true
    }

    private func isCurrent(_ entry: IceAuthFileEntry) -> Bool {
        guard let authEntries, entry.protocol_name != nil, entry.network_id != nil,
              entry.auth_name != nil else { return false }
        let protocolName = text(entry.protocol_name), networkID = text(entry.network_id)
        let authName = text(entry.auth_name)
        return (0..<authCount).contains { index in
            let current = authEntries[index]
            return text(current.protocol_name) == protocolName &&
                text(current.network_id) == networkID && text(current.auth_name) == authName
        }
    }

    /// Rewrites ~/.ICEauthority without this server's old entries, adding the
    /// current ones unless the server is closing.
    private func writeAuthFile(restore: Bool) -> Bool {
        guard let name = IceAuthFileName() else { return false }
        let path = String(cString: name)
        guard IceLockAuthFile(path, 10, 2, 600) == IceAuthLockSuccess else { return false }
        defer { IceUnlockAuthFile(path) }

        var preserved: [UnsafeMutablePointer<IceAuthFileEntry>] = []
        defer { preserved.forEach { IceFreeAuthFileEntry($0) } }
        if let input = fopen(path, "rb") {
            while let entry = IceReadAuthFileEntry(input) {
                if isCurrent(entry.pointee) { IceFreeAuthFileEntry(entry) } else { preserved.append(entry) }
            }
            fclose(input)
        }

        let oldMask = umask(0o077)
        defer { umask(oldMask) }
        guard let output = fopen(path, "wb") else { return false }
        var ok = true
        for entry in preserved where ok { ok = IceWriteAuthFileEntry(output, entry) != 0 }
        if !restore, let authEntries {
            for index in 0..<authCount where ok {
                let auth = authEntries[index]
                var entry = IceAuthFileEntry(
                    protocol_name: auth.protocol_name, protocol_data_length: 0,
                    protocol_data: emptyProtocolData, network_id: auth.network_id,
                    auth_name: auth.auth_name, auth_data_length: auth.auth_data_length,
                    auth_data: auth.auth_data
                )
                ok = IceWriteAuthFileEntry(output, &entry) != 0
            }
        }
        if fclose(output) != 0 { ok = false }
        if chmod(path, 0o600) != 0 { ok = false }
        return ok
    }

    // MARK: Save protocol

    private func beginSave(saveType: Int32, shutdown: Bool, interactStyle: Int32, fast: Bool) -> Bool {
        if saveInProgress {
            if shutdown { saveShutdown = true; return true }
            return false
        }
        saveInProgress = true
        saveShutdown = shutdown
        saveFailed = false
        saveCancelled = false
        var count = 0
        for client in clients where client.active {
            client.saveDone = false
            client.phase2Requested = false
            if let sms = client.sms {
                SmsSaveYourself(sms, saveType, shutdown ? 1 : 0, interactStyle, fast ? 1 : 0)
            }
            count += 1
        }
        if count == 0 { saveInProgress = false }
        return true
    }

    private func progressSave() {
        guard saveInProgress else { return }
        let pending = clients.filter { $0.active && !$0.saveDone }
        if pending.isEmpty {
            let shutdown = saveShutdown && !saveCancelled
            let active = clients.filter(\.active).compactMap(\.sms)
            active.forEach { SmsSaveComplete($0) }
            if shutdown { active.forEach { SmsDie($0) } }
            saveInProgress = false
            notify(.saveDone, nil, first: saveFailed ? 0 : 1, second: shutdown ? 1 : 0)
            return
        }
        // Phase two starts once every client still saving has asked for it.
        guard pending.allSatisfy(\.phase2Requested) else { return }
        for client in pending {
            client.phase2Requested = false
            if let sms = client.sms { SmsSaveYourselfPhase2(sms) }
        }
    }

    // MARK: libSM callbacks

    private func accept(sms: SmsConn?, mask: UnsafeMutablePointer<UInt>?,
                        callbacks: UnsafeMutablePointer<SmsCallbacks>?) -> Bool {
        guard let mask, let callbacks else { return false }
        let client = XSMPClient(server: self, sms: sms)
        clients.insert(client, at: 0)
        let data = client.opaque

        callbacks.pointee.register_client.callback = { sms, data, previousID in
            guard let client = XSMPClient.from(data) else { return 0 }
            return client.server.register(client, sms: sms, previousID: previousID) ? 1 : 0
        }
        callbacks.pointee.register_client.manager_data = data
        callbacks.pointee.save_yourself_request.callback = { sms, data, type, shutdown, style, fast, global in
            guard let client = XSMPClient.from(data) else { return }
            let server = client.server
            server.notify(.saveRequest, client, first: type, second: shutdown, third: style,
                          fourth: (fast != 0 ? 1 : 0) | (global != 0 ? 2 : 0))
            if global == 0 {
                SmsSaveYourself(sms, type, shutdown, style, fast)
            } else {
                _ = server.beginSave(saveType: type, shutdown: shutdown != 0,
                                     interactStyle: style, fast: fast != 0)
            }
        }
        callbacks.pointee.save_yourself_request.manager_data = data
        callbacks.pointee.save_yourself_phase2_request.callback = { sms, data in
            guard let client = XSMPClient.from(data) else { return }
            let server = client.server
            server.notify(.phase2Request, client)
            if server.saveInProgress {
                client.phase2Requested = true
                server.progressSave()
            } else {
                SmsSaveYourselfPhase2(sms)
            }
        }
        callbacks.pointee.save_yourself_phase2_request.manager_data = data
        callbacks.pointee.save_yourself_done.callback = { sms, data, success in
            guard let client = XSMPClient.from(data) else { return }
            let server = client.server
            server.notify(.saveDone, client, first: success != 0 ? 1 : 0)
            guard server.saveInProgress else { SmsSaveComplete(sms); return }
            client.saveDone = true
            if success == 0 { server.saveFailed = true }
            server.progressSave()
        }
        callbacks.pointee.save_yourself_done.manager_data = data
        callbacks.pointee.interact_request.callback = { _, data, dialogType in
            guard let client = XSMPClient.from(data) else { return }
            client.server.notify(.interactRequest, client, first: dialogType)
        }
        callbacks.pointee.interact_request.manager_data = data
        callbacks.pointee.interact_done.callback = { _, data, cancelShutdown in
            guard let client = XSMPClient.from(data) else { return }
            client.server.interactDone(client, cancelShutdown: cancelShutdown != 0)
        }
        callbacks.pointee.interact_done.manager_data = data
        callbacks.pointee.close_connection.callback = { sms, data, count, reasons in
            if let client = XSMPClient.from(data) { client.server.closeConnection(client, sms: sms, reasons: count) }
            if count > 0 { SmFreeReasons(count, reasons) }
        }
        callbacks.pointee.close_connection.manager_data = data
        callbacks.pointee.set_properties.callback = { _, data, count, properties in
            if let client = XSMPClient.from(data) {
                client.server.setProperties(client, count: count, properties: properties)
            } else {
                for index in 0..<Int(count) { if let property = properties?[index] { SmFreeProperty(property) } }
            }
            free(properties)
        }
        callbacks.pointee.set_properties.manager_data = data
        callbacks.pointee.delete_properties.callback = { _, data, count, names in
            let deleted = (0..<Int(count)).map { text(names?[$0]) }
            for index in 0..<Int(count) { free(names?[index]) }
            free(names)
            guard let client = XSMPClient.from(data) else { return }
            client.properties.removeAll { deleted.contains($0.name) }
            client.server.notify(.propertiesChanged, client, first: Int32(client.properties.count))
        }
        callbacks.pointee.delete_properties.manager_data = data
        callbacks.pointee.get_properties.callback = { sms, data in
            XSMPSessionServer.returnProperties(sms, XSMPClient.from(data)?.properties ?? [])
        }
        callbacks.pointee.get_properties.manager_data = data

        mask.pointee = UInt(SmsRegisterClientProcMask | SmsSaveYourselfRequestProcMask |
            SmsSaveYourselfP2RequestProcMask | SmsSaveYourselfDoneProcMask |
            SmsInteractRequestProcMask | SmsInteractDoneProcMask |
            SmsCloseConnectionProcMask | SmsSetPropertiesProcMask |
            SmsDeletePropertiesProcMask | SmsGetPropertiesProcMask)
        notify(.accepted, client, first: client.ice.map { IceConnectionNumber($0) } ?? -1)
        return true
    }

    private func register(_ client: XSMPClient, sms: SmsConn?,
                          previousID: UnsafeMutablePointer<CChar>?) -> Bool {
        var selected = text(previousID)
        if selected.isEmpty, let sms, let generated = SmsGenerateClientID(sms) {
            selected = String(cString: generated)
            free(generated)
        }
        guard !selected.isEmpty,
              !clients.contains(where: { $0 !== client && $0.active && $0.clientID == selected })
        else { return false }
        client.clientID = selected
        client.active = true
        // libSM keeps its own copy of the reply's client ID.
        _ = selected.withCString { SmsRegisterClientReply(sms, UnsafeMutablePointer(mutating: $0)) }
        notify(.registered, client, selected, first: previousID != nil ? 1 : 0)
        if let previousID {
            free(previousID)
        } else if let sms {
            SmsSaveYourself(sms, SmSaveLocal, 0, SmInteractStyleNone, 0)
        }
        return true
    }

    private func interactDone(_ client: XSMPClient, cancelShutdown: Bool) {
        notify(.interactDone, client, first: cancelShutdown ? 1 : 0)
        guard cancelShutdown, saveInProgress, saveShutdown else { return }
        for other in clients where other.active { if let sms = other.sms { SmsShutdownCancelled(sms) } }
        saveCancelled = true
        saveInProgress = false
        notify(.shutdownCancelled, client)
    }

    private func closeConnection(_ client: XSMPClient, sms: SmsConn?, reasons: Int32) {
        let fd = client.ice.map { IceConnectionNumber($0) } ?? -1
        clients.removeAll { $0 === client }
        notify(.closed, client, first: fd, second: reasons)
        if saveInProgress { client.saveDone = true }
        if let sms { SmsCleanUp(sms) }
        client.sms = nil
        if let ice = client.ice {
            forget(ice)
            IceSetShutdownNegotiation(ice, 0)
            IceCloseConnection(ice)
        }
        client.ice = nil
        progressSave()
    }

    private func setProperties(_ client: XSMPClient, count: Int32,
                               properties: UnsafeMutablePointer<UnsafeMutablePointer<SmProp>?>?) {
        for index in 0..<Int(count) {
            guard let property = properties?[index] else { continue }
            let prop = property.pointee
            let values = (0..<Int(prop.num_vals)).map { valueIndex -> Data in
                let value = prop.vals[valueIndex]
                guard value.length > 0, let bytes = value.value else { return Data() }
                return Data(bytes: bytes, count: Int(value.length))
            }
            let copy = XSMPPropertySnapshot(name: text(prop.name), type: text(prop.type), values: values)
            SmFreeProperty(property)
            if let existing = client.properties.firstIndex(where: { $0.name == copy.name }) {
                client.properties[existing] = copy
            } else {
                client.properties.append(copy)
            }
        }
        notify(.propertiesChanged, client, first: Int32(client.properties.count))
    }

    /// Answers GetProperties with C copies that are freed once libSM has sent them.
    private static func returnProperties(_ sms: SmsConn?, _ properties: [XSMPPropertySnapshot]) {
        var allocated: [UnsafeMutablePointer<SmProp>?] = properties.map { property in
            let values = UnsafeMutablePointer<SmPropValue>.allocate(capacity: max(property.values.count, 1))
            for (index, data) in property.values.enumerated() {
                let bytes = malloc(max(data.count, 1))!
                data.copyBytes(to: bytes.assumingMemoryBound(to: UInt8.self), count: data.count)
                values[index] = SmPropValue(length: Int32(data.count), value: bytes)
            }
            let prop = UnsafeMutablePointer<SmProp>.allocate(capacity: 1)
            prop.initialize(to: SmProp(name: strdup(property.name), type: strdup(property.type),
                                       num_vals: Int32(property.values.count), vals: values))
            return prop
        }
        allocated.withUnsafeMutableBufferPointer { buffer in
            SmsReturnProperties(sms, Int32(buffer.count), buffer.count > 0 ? buffer.baseAddress : nil)
        }
        for case let prop? in allocated {
            for index in 0..<Int(prop.pointee.num_vals) { free(prop.pointee.vals[index].value) }
            free(prop.pointee.name)
            free(prop.pointee.type)
            prop.pointee.vals.deallocate()
            prop.deallocate()
        }
    }
}
