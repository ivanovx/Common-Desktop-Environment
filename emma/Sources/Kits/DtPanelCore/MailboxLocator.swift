import Foundation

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
