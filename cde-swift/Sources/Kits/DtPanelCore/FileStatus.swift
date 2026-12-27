import Foundation

// MARK: - Поща / файл (MONITOR_TYPE mail|file)

public struct FileStatus: Equatable, Sendable {
    public var exists: Bool
    public var size: UInt64
    public var modified: Date?
    /// „Има съдържание“ – индикаторът за нова поща / променен файл.
    public var hasContent: Bool { exists && size > 0 }
    public init(exists: Bool, size: UInt64, modified: Date?) {
        self.exists = exists; self.size = size; self.modified = modified
    }

    public init(path: String) {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: path) else {
            self.init(exists: false, size: 0, modified: nil)
            return
        }
        self.init(exists: true, size: (attributes[.size] as? NSNumber)?.uint64Value ?? 0,
                  modified: attributes[.modificationDate] as? Date)
    }
}

public enum MailboxLocator {
    public static func defaultPath(environment: [String: String] = ProcessInfo.processInfo.environment) -> String {
        if let m = environment["MAIL"], !m.isEmpty { return m }
        let user = environment["USER"] ?? environment["LOGNAME"] ?? NSUserName()
        for base in ["/var/mail", "/var/spool/mail"] {
            let p = "\(base)/\(user)"
            if FileManager.default.fileExists(atPath: p) { return p }
        }
        return "/var/mail/\(user)"
    }
}
