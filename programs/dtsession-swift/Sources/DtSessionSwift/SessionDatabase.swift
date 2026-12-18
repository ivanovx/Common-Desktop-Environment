import Foundation
#if canImport(Glibc)
import Glibc
#else
import Darwin
#endif

/// The client database `dtsession.db` (C SmDB.c): an Xrm file with the
/// proxy (ICCCM, non-XSMP) clients and the XSMP clients of a session.
///
///     ! dtsession.db
///     !
///     .version: DtSession
///     .dtsessionID: 1.0
///     !
///     ProxyClient.PC0: PC0
///     PC0.ClientHost: host          (only for a remote client)
///     PC0.Command.0: xterm
///     PC0.ScreenNum: 0
///     !
///     Client.C0: C0
///     C0.SessionID: 1012...
///     C0.Program: dtpad
///     C0.RestartCommand.0: dtpad
///     C0.RestartHint: 1
///
/// The C writer prints values as they are; this one escapes backslashes and
/// line breaks the way Xrm reads them back, so a value with a newline no
/// longer breaks the file. Both readers accept both.
enum SessionDatabase {
    /// `SM_VENDOR_NAME`, `SM_RELEASE_NAME`.
    static let vendorName = "DtSession"
    static let releaseName = "1.0"

    /// XSMP restart style hints.
    enum RestartHint: Int {
        case ifRunning = 0, anyway = 1, immediately = 2, never = 3
    }

    struct XSMPRecord: Equatable {
        var clientID: String
        var clientHost: String?
        var program: String?
        var workingDirectory: String?
        var screenNumber = 0
        var restartCommand: [String]?
        var cloneCommand: [String]?
        var discardCommand: [String]?
        var environment: [String]?
        var restartHint = RestartHint.ifRunning.rawValue
    }

    struct ProxyRecord: Equatable {
        var clientHost: String?
        var command: [String]?
        var screenNumber = 0
    }

    struct Contents {
        var version: String
        var sessionID: String
        var xsmpClients: [XSMPRecord]
        var proxyClients: [ProxyRecord]
    }

    // MARK: - reading (`OpenInputClientDB`, `GetXSMPClientDBRec`, `GetProxyClientDBRec`)

    /// Nil when the file cannot be read or lacks `.version` or
    /// `.dtsessionID`, as in C.
    static func read(_ path: String) -> Contents? {
        guard let data = FileManager.default.contents(atPath: path) else { return nil }
        let resources = XrmFile.parse(String(decoding: data, as: UTF8.self))
        var values: [String: String] = [:]
        for (key, value) in resources { values[key] = value }
        guard let version = values[".version"] ?? values["version"],
              let sessionID = values[".dtsessionID"] ?? values["dtsessionID"] else { return nil }

        func ids(_ className: String) -> [String] {
            resources.compactMap { key, value in
                let parts = key.split(separator: ".", omittingEmptySubsequences: true)
                return parts.count == 2 && parts[0] == className ? value : nil
            }
        }
        func string(_ id: String, _ name: String) -> String? { values[id + "." + name] }
        func integer(_ id: String, _ name: String) -> Int {
            string(id, name).map { atoi($0) }.map(Int.init) ?? 0
        }
        func array(_ id: String, _ name: String) -> [String]? {
            let prefix = id + "." + name + "."
            var indexed: [Int: String] = [:]
            for (key, value) in values where key.hasPrefix(prefix) {
                if let index = Int(key.dropFirst(prefix.count)), index >= 0 { indexed[index] = value }
            }
            guard !indexed.isEmpty else { return nil }
            // C sizes the array by the count and ends it at the first hole.
            var result: [String] = []
            while let value = indexed[result.count], result.count < indexed.count { result.append(value) }
            return result
        }

        let xsmp = ids("Client").map { id in
            XSMPRecord(clientID: string(id, "SessionID") ?? "",
                       clientHost: string(id, "ClientHost"),
                       program: string(id, "Program"),
                       workingDirectory: string(id, "Cwd"),
                       screenNumber: integer(id, "ScreenNum"),
                       restartCommand: array(id, "RestartCommand"),
                       cloneCommand: array(id, "CloneCommand"),
                       discardCommand: array(id, "DiscardCommand"),
                       environment: array(id, "Environment"),
                       restartHint: integer(id, "RestartHint"))
        }
        let proxy = ids("ProxyClient").map { id in
            ProxyRecord(clientHost: string(id, "ClientHost"),
                        command: array(id, "Command"),
                        screenNumber: integer(id, "ScreenNum"))
        }
        return Contents(version: version, sessionID: sessionID, xsmpClients: xsmp, proxyClients: proxy)
    }

    /// `CheckRequiredProperties` of SmRestore.c: a client that cannot be
    /// restarted is reported and skipped.
    static func isRestartable(_ record: XSMPRecord, database: String) -> Bool {
        var ok = true
        if record.program == nil {
            fputs("dtsession-swift: client '\(record.clientID)' in \(database) lacks the property SmProgram\n", stderr)
            ok = false
        }
        if record.restartCommand?.first?.isEmpty != false {
            fputs("dtsession-swift: client '\(record.clientID)' in \(database) lacks the property SmRestartCommand\n", stderr)
            ok = false
        }
        return ok
    }

    /// `CheckRequiredFields`.
    static func isRestartable(_ record: ProxyRecord, index: Int, database: String) -> Bool {
        guard record.command?.first?.isEmpty == false else {
            fputs("dtsession-swift: the resource 'Command' is missing for client '\(index)' in \(database)\n", stderr)
            return false
        }
        return true
    }

    // MARK: - writing (`OpenOutputClientDB`, `Put*ClientDBRec`, `CloseClientDB`)

    /// The previous file is kept under a temporary name until the new one
    /// is complete, and put back if writing fails. Proxy clients come first.
    @discardableResult
    static func write(_ path: String, version: String = vendorName, sessionID: String = releaseName,
                      xsmpClients: [XSMPRecord], proxyClients: [ProxyRecord]) -> Bool {
        var text = "! dtsession.db\n!\n.version: \(version)\n.dtsessionID: \(sessionID)\n"
        for (index, record) in proxyClients.enumerated() {
            let id = "PC\(index)"
            text += "!\nProxyClient.\(id): \(id)\n"
            put(&text, id, "ClientHost", record.clientHost)
            put(&text, id, "Command", record.command)
            text += "\(id).ScreenNum: \(record.screenNumber)\n"
        }
        for (index, record) in xsmpClients.enumerated() {
            let id = "C\(index)"
            text += "!\nClient.\(id): \(id)\n"
            put(&text, id, "SessionID", record.clientID)
            put(&text, id, "ClientHost", record.clientHost)
            put(&text, id, "Program", record.program)
            put(&text, id, "Cwd", record.workingDirectory)
            text += "\(id).ScreenNum: \(record.screenNumber)\n"
            put(&text, id, "RestartCommand", record.restartCommand)
            put(&text, id, "CloneCommand", record.cloneCommand)
            put(&text, id, "DiscardCommand", record.discardCommand)
            put(&text, id, "Environment", record.environment)
            text += "\(id).RestartHint: \(record.restartHint)\n"
        }

        var temporary = path
        for number in 0... {
            temporary = path + String(number)
            if access(temporary, F_OK) != 0 { break }
        }
        if rename(path, temporary) != 0 && errno != ENOENT {
            fputs("dtsession-swift: \(path) cannot be opened for writing; the session will not be saved\n", stderr)
            return false
        }
        let written = FileManager.default.createFile(atPath: path, contents: Data(text.utf8),
                                                     attributes: [.posixPermissions: 0o600])
        if written {
            unlink(temporary)
        } else {
            unlink(path)
            _ = rename(temporary, path)
            fputs("dtsession-swift: \(path) cannot be opened for writing; the session will not be saved\n", stderr)
        }
        return written
    }

    private static func put(_ text: inout String, _ id: String, _ name: String, _ value: String?) {
        guard let value else { return }
        text += "\(id).\(name): \(XrmFile.escape(value))\n"
    }

    private static func put(_ text: inout String, _ id: String, _ name: String, _ values: [String]?) {
        guard let values else { return }
        for (index, value) in values.enumerated() {
            text += "\(id).\(name).\(index): \(XrmFile.escape(value))\n"
        }
    }

    // MARK: - from connected clients (`OutputXSMPClients`)

    /// The records C writes for the connected clients: those with
    /// `RestartNever` or without SmProgram/SmRestartCommand are left out.
    static func records(for clients: [XSMPClientSnapshot], screens: [String: Int] = [:]) -> [XSMPRecord] {
        clients.compactMap { client in
            var hint = RestartHint.ifRunning.rawValue
            if let property = client.property("SmRestartStyleHint"), property.type == "CARD8",
               let byte = property.values.first?.first {
                hint = Int(byte)
            }
            guard hint != RestartHint.never.rawValue else { return nil }
            guard let program = stringValues(client.property("SmProgram"))?.first else {
                fputs("dtsession-swift: client \(client.clientID) did not set SmProgram and will not be saved\n", stderr)
                return nil
            }
            guard let restart = stringValues(client.property("SmRestartCommand")) else {
                fputs("dtsession-swift: \(program) did not set SmRestartCommand and will not be saved\n", stderr)
                return nil
            }
            let clone = stringValues(client.property("SmCloneCommand"))
            if clone == nil {
                fputs("dtsession-swift: \(program) did not set SmCloneCommand\n", stderr)
            }
            let host = client.clientHost.firstIndex(of: "/").map {
                String(client.clientHost[client.clientHost.index(after: $0)...])
            } ?? client.clientHost
            return XSMPRecord(clientID: client.clientID,
                              clientHost: host.isEmpty ? nil : host,
                              program: program,
                              workingDirectory: stringValues(client.property("SmCurrentDirectory"))?.first,
                              screenNumber: screens[client.clientID] ?? 0,
                              restartCommand: restart,
                              cloneCommand: clone,
                              discardCommand: stringValues(client.property("SmDiscardCommand")),
                              environment: stringValues(client.property("SmEnvironment")),
                              restartHint: hint)
        }
    }

    private static func stringValues(_ property: XSMPPropertySnapshot?) -> [String]? {
        guard let property, property.type == "ARRAY8" || property.type == "LISTofARRAY8" else {
            return nil
        }
        return property.values.map { value in
            String(decoding: value.prefix(while: { $0 != 0 }), as: UTF8.self)
        }
    }
}

/// The subset of the Xrm file syntax the session files use: comments,
/// `#` directives (ignored), continued lines, `name: value` with the value
/// escapes `\n`, `\\`, `\ ` and `\ooo`.
enum XrmFile {
    static func parse(_ text: String) -> [(String, String)] {
        var result: [(String, String)] = []
        var logical = ""
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        for (index, rawLine) in lines.enumerated() {
            var line = Substring(rawLine)
            if line.hasSuffix("\r") { line = line.dropLast() }
            // An odd number of trailing backslashes continues the line.
            let trailing = line.reversed().prefix(while: { $0 == "\\" }).count
            if trailing % 2 == 1 && index + 1 < lines.count {
                logical += line.dropLast()
                continue
            }
            logical += line
            defer { logical = "" }
            let trimmed = logical.drop(while: { $0 == " " || $0 == "\t" })
            guard let first = trimmed.first, first != "!", first != "#",
                  let colon = trimmed.firstIndex(of: ":") else { continue }
            let key = trimmed[..<colon].trimmingCharacters(in: .whitespaces)
            guard !key.isEmpty else { continue }
            let value = trimmed[trimmed.index(after: colon)...].drop(while: { $0 == " " || $0 == "\t" })
            result.append((key, unescape(value)))
        }
        return result
    }

    static func escape(_ value: String) -> String {
        var result = ""
        for (offset, character) in value.enumerated() {
            switch character {
            case "\\": result += "\\\\"
            case "\n": result += "\\n"
            case "\r": result += "\\015"
            case " " where offset == 0, "\t" where offset == 0: result += "\\" + String(character)
            default: result.append(character)
            }
        }
        return result
    }

    static func unescape(_ value: Substring) -> String {
        var bytes: [UInt8] = []
        let source = Array(value.utf8)
        var index = 0
        while index < source.count {
            let byte = source[index]
            guard byte == UInt8(ascii: "\\"), index + 1 < source.count else {
                bytes.append(byte); index += 1; continue
            }
            let next = source[index + 1]
            if next == UInt8(ascii: "n") {
                bytes.append(10); index += 2
            } else if index + 3 < source.count,
                      (UInt8(ascii: "0")...UInt8(ascii: "7")).contains(next),
                      (UInt8(ascii: "0")...UInt8(ascii: "7")).contains(source[index + 2]),
                      (UInt8(ascii: "0")...UInt8(ascii: "7")).contains(source[index + 3]) {
                let octal = (Int(next) - 48) * 64 + (Int(source[index + 2]) - 48) * 8 + Int(source[index + 3]) - 48
                bytes.append(UInt8(truncatingIfNeeded: octal)); index += 4
            } else {
                bytes.append(next); index += 2
            }
        }
        return String(decoding: bytes, as: UTF8.self)
    }
}
