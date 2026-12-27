import CDEVersion
import Dispatch
import DtsessionICE
import DtsessionSM
import Foundation
#if canImport(Glibc)
import Glibc
#endif

extension XSMPSessionServer {
    // MARK: Authentication

    func initializeAuthentication() -> Bool {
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
    func writeAuthFile(restore: Bool) -> Bool {
        guard let name = IceAuthFileName() else { return false }
        let path = String(cString: name)
        guard dtsession_ice_lock_auth_file(path) != 0 else { return false }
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
}
