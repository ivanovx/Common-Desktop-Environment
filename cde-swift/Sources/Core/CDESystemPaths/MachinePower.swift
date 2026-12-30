import Foundation

/// Turning the computer off or on again. The session ends first; then
/// dtlogin does it, as root, or without dtlogin the session itself, where
/// the system lets the user.
public enum MachinePower: String, CaseIterable, Sendable {
    case shutDown, restart

    /// Set by dtlogin in a session that may ask for it.
    public static let loginVariable = "DTLOGIN_POWER"

    /// How the session tells dtlogin through Xsession. Not small numbers,
    /// which a script that failed may give as well.
    public var sessionExitCode: Int32 { self == .shutDown ? 86 : 87 }

    public init?(sessionExitCode code: Int32) {
        guard let power = Self.allCases.first(where: { $0.sessionExitCode == code }) else { return nil }
        self = power
    }

    /// The name on the bus of the request to the session manager.
    public var operation: String { self == .shutDown ? "XSession_Shut_Down" : "XSession_Restart" }

    public init?(operation: String) {
        guard let power = Self.allCases.first(where: { $0.operation == operation }) else { return nil }
        self = power
    }

    /// The answer of a session manager that may not do it by itself.
    public static let needsPassword = "A password is needed."

    // MARK: without dtlogin

    /// The program of the system that does it.
    public var command: [String] { command { FileManager.default.fileExists(atPath: $0) } }

    func command(exists: (String) -> Bool) -> [String] {
        #if os(Linux)
        let verb = self == .shutDown ? "poweroff" : "reboot"
        if exists("/run/systemd/system"), exists("/usr/bin/systemctl") { return ["/usr/bin/systemctl", verb] }
        // elogind.
        if exists("/run/systemd/seats"), exists("/usr/bin/loginctl") { return ["/usr/bin/loginctl", verb] }
        return ["/sbin/shutdown", self == .shutDown ? "-h" : "-r", "now"]
        #else
        return ["/sbin/shutdown", self == .shutDown ? "-p" : "-r", "now"]
        #endif
    }

    /// Asks logind whether the user may do it without a password; nil
    /// where `command` is not one of logind.
    public var permissionQuery: [String]? {
        guard command.count == 2 else { return nil }
        return ["/usr/bin/dbus-send", "--system", "--print-reply=literal", "--dest=org.freedesktop.login1",
                "/org/freedesktop/login1", "org.freedesktop.login1.Manager." + (self == .shutDown ? "CanPowerOff" : "CanReboot")]
    }

    /// `answer`: what `permissionQuery` printed.
    public func isAllowed(answer: String?) -> Bool {
        if geteuid() == 0 { return true }
        if permissionQuery != nil { return answer?.trimmingCharacters(in: .whitespacesAndNewlines) == "yes" }
        #if os(Linux)
        return false
        #else
        // Setuid root and only for the group operator.
        return access(command[0], X_OK) == 0
        #endif
    }
}
