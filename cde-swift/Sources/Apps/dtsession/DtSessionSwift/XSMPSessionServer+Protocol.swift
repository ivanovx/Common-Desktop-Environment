import CDEVersion
import Dispatch
import DtsessionICE
import DtsessionSM
import Foundation
#if canImport(Glibc)
import Glibc
#endif

extension XSMPSessionServer {
    // MARK: Save protocol

    func beginSave(saveType: Int32, shutdown: Bool, interactStyle: Int32, fast: Bool) -> Bool {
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

    func progressSave() {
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

    func accept(sms: SmsConn?, mask: UnsafeMutablePointer<UInt>?,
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

    func interactDone(_ client: XSMPClient, cancelShutdown: Bool) {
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
