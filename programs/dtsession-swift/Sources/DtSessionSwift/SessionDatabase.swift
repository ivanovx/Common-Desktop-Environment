import Foundation
#if canImport(Glibc)
import Glibc
#else
import Darwin
#endif

/// Writes the XSMP portion of CDE's Xrm `dtsession.db` format. Unknown
/// resources and legacy ProxyClient records are kept when the file is updated.
enum SessionDatabase {
    struct RestorableClient {
        let clientID: String
        let clientHost: String
        let program: String
        let workingDirectory: String?
        let restartCommand: [String]
        let environment: [String]
        let screenNumber: Int
    }

    static func save(_ clients: [XSMPClientSnapshot]) throws {
        let directory = try sessionDirectory()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        directory.path.withCString { path in _ = chmod(path, mode_t(0o700)) }
        let databaseURL = directory.appendingPathComponent("dtsession.db")
        let existing: String
        if FileManager.default.fileExists(atPath: databaseURL.path) {
            existing = try String(contentsOf: databaseURL, encoding: .utf8)
        } else {
            existing = ""
        }
        var lines = preservedLines(from: existing)
        if !lines.contains(where: { $0.hasPrefix(".version:") }) {
            lines.insert(contentsOf: ["! dtsession.db", "", ".version: DtSession"], at: 0)
        }
        if !lines.contains(where: { $0.hasPrefix(".dtsessionID:") }) {
            let versionIndex = lines.firstIndex(where: { $0.hasPrefix(".version:") }) ?? -1
            lines.insert(".dtsessionID: 1.0", at: versionIndex + 1)
        }

        let records = clients.compactMap { record(for: $0) }
        for (index, record) in records.enumerated() {
            let clientKey = "C\(index)"
            lines.append("!")
            lines.append("Client.\(clientKey): \(clientKey)")
            append(record.clientID, resource: "\(clientKey).SessionID", to: &lines)
            if !record.clientHost.isEmpty {
                append(record.clientHost, resource: "\(clientKey).ClientHost", to: &lines)
            }
            append(record.program, resource: "\(clientKey).Program", to: &lines)
            append(record.workingDirectory, resource: "\(clientKey).Cwd", to: &lines)
            append("0", resource: "\(clientKey).ScreenNum", to: &lines)
            append(record.restartHint, resource: "\(clientKey).RestartHint", to: &lines)
            append(record.restartCommand, resource: "\(clientKey).RestartCommand", to: &lines)
            append(record.cloneCommand, resource: "\(clientKey).CloneCommand", to: &lines)
            append(record.discardCommand, resource: "\(clientKey).DiscardCommand", to: &lines)
            append(record.environment, resource: "\(clientKey).Environment", to: &lines)
        }

        let output = lines.joined(separator: "\n") + "\n"
        try Data(output.utf8).write(to: databaseURL, options: .atomic)
        databaseURL.path.withCString { path in _ = chmod(path, mode_t(0o600)) }
    }

    static func loadRestorableClients() throws -> [RestorableClient] {
        let databaseURL = try sessionDirectory().appendingPathComponent("dtsession.db")
        guard let contents = try? String(contentsOf: databaseURL, encoding: .utf8) else { return [] }
        var resources: [String: String] = [:]
        for rawLine in contents.split(whereSeparator: \.isNewline) {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("!") else { continue }
            guard let separator = line.firstIndex(of: ":") else { continue }
            let key = String(line[..<separator]).trimmingCharacters(in: .whitespaces)
            let value = String(line[line.index(after: separator)...])
                .trimmingCharacters(in: .whitespaces)
            resources[key] = unescape(value)
        }

        let clientIDs = resources.keys.compactMap { key -> String? in
            guard let value = resources[key] else { return nil }
            guard key.hasPrefix("Client.C"), value.hasPrefix("C"),
                  let index = Int(key.dropFirst("Client.C".count)), index >= 0,
                  value == "C\(index)" else { return nil }
            return value
        }.sorted { numericSuffix($0) < numericSuffix($1) }

        return clientIDs.compactMap { key in
            let prefix = "\(key)."
            func scalar(_ name: String) -> String? { resources[prefix + name] }
            func array(_ name: String) -> [String] {
                resources.keys.compactMap { resource -> (Int, String)? in
                    guard resource.hasPrefix(prefix + name + "."),
                          let index = Int(resource.dropFirst((prefix + name + ".").count)),
                          let value = resources[resource] else { return nil }
                    return (index, value)
                }.sorted { $0.0 < $1.0 }.map(\.1)
            }
            guard let clientID = scalar("SessionID"),
                  let program = scalar("Program"), !program.isEmpty,
                  Int(scalar("RestartHint") ?? "0") != 0 else { return nil }
            let command = array("RestartCommand")
            guard command.first?.isEmpty == false else { return nil }
            return RestorableClient(
                clientID: clientID,
                clientHost: scalar("ClientHost") ?? "",
                program: program,
                workingDirectory: scalar("Cwd"),
                restartCommand: command,
                environment: array("Environment"),
                screenNumber: Int(scalar("ScreenNum") ?? "0") ?? 0
            )
        }
    }

    private struct Record {
        let clientID: String
        let clientHost: String
        let program: String
        let workingDirectory: String?
        let restartHint: String
        let restartCommand: [String]
        let cloneCommand: [String]?
        let discardCommand: [String]?
        let environment: [String]?
    }

    private static func record(for client: XSMPClientSnapshot) -> Record? {
        guard let program = stringValues(client.property("SmProgram"))?.first,
              !program.isEmpty,
              let restartCommand = stringValues(client.property("SmRestartCommand")),
              let executable = restartCommand.first, !executable.isEmpty else { return nil }
        let restartHint = client.property("SmRestartStyleHint")
        let hint = restartHint?.type == "CARD8"
            ? (restartHint?.values.first?.first ?? 1)
            : 1
        guard hint != 0 else { return nil }
        let host = client.clientHost.split(separator: "/", maxSplits: 1).last.map(String.init)
            ?? client.clientHost
        return Record(
            clientID: client.clientID,
            clientHost: host,
            program: program,
            workingDirectory: stringValues(client.property("SmCurrentDirectory"))?.first,
            restartHint: String(hint),
            restartCommand: restartCommand,
            cloneCommand: stringValues(client.property("SmCloneCommand")),
            discardCommand: stringValues(client.property("SmDiscardCommand")),
            environment: stringValues(client.property("SmEnvironment"))
        )
    }

    private static func stringValues(_ property: XSMPPropertySnapshot?) -> [String]? {
        guard let property, property.type == "ARRAY8" || property.type == "LISTofARRAY8" else {
            return nil
        }
        let values = property.values.compactMap { value -> String? in
            let textBytes = value.prefix(while: { $0 != 0 })
            return String(data: Data(textBytes), encoding: .utf8)
        }
        return values.count == property.values.count ? values : nil
    }

    private static func append(_ value: String?, resource: String, to lines: inout [String]) {
        guard let value else { return }
        lines.append("\(resource): \(escape(value))")
    }

    private static func append(_ values: [String]?, resource: String, to lines: inout [String]) {
        guard let values else { return }
        for (index, value) in values.enumerated() {
            lines.append("\(resource).\(index): \(escape(value))")
        }
    }

    private static func escape(_ value: String) -> String {
        value.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\r")
    }

    private static func unescape(_ value: String) -> String {
        var result = ""
        var escaped = false
        for character in value {
            if escaped {
                switch character {
                case "n": result.append("\n")
                case "r": result.append("\r")
                default: result.append(character)
                }
                escaped = false
            } else if character == "\\" {
                escaped = true
            } else {
                result.append(character)
            }
        }
        if escaped { result.append("\\") }
        return result
    }

    private static func sessionDirectory() throws -> URL {
        let session = ProcessInfo.processInfo.environment["DTSESSION_SESSION"] ?? "current"
        guard !session.isEmpty,
              session.allSatisfy({ $0.isLetter || $0.isNumber || "-_".contains($0) }) else {
            throw SessionDatabaseError.invalidSessionName
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".dt/sessions", isDirectory: true)
            .appendingPathComponent(session, isDirectory: true)
    }

    private static func numericSuffix(_ value: String) -> Int {
        Int(value.dropFirst()) ?? 0
    }

    private static func preservedLines(from contents: String) -> [String] {
        var result: [String] = []
        for line in contents.split(separator: "\n", omittingEmptySubsequences: false).map(String.init) {
            if isXSMPResource(line) { continue }
            result.append(line)
        }
        return result
    }

    private static func isXSMPResource(_ line: String) -> Bool {
        guard let separator = line.firstIndex(of: ":") else { return false }
        let key = String(line[..<separator]).trimmingCharacters(in: .whitespaces)
        if key.hasPrefix("Client.C") {
            let digits = key.dropFirst("Client.C".count).prefix(while: { $0.isNumber })
            return !digits.isEmpty && key.dropFirst("Client.C".count + digits.count).isEmpty
        }
        guard key.first == "C" else { return false }
        let suffix = key.dropFirst()
        let digits = suffix.prefix(while: { $0.isNumber })
        return !digits.isEmpty && suffix.dropFirst(digits.count).first == "."
    }
}

private enum SessionDatabaseError: Error {
    case invalidSessionName
}
