import CPAM
#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// Checks the password of the user who runs it, for programs without the
/// right to read the hashes. Linux-PAM brings `unix_chkpwd` for that;
/// where there is none, `dtcheckpass` does the same: the arguments are the
/// user and "nullok" or "nonull", the password comes on standard input and
/// ends with a zero, and the exit status is that of PAM.
public enum PasswordHelper {
    static let maximumLength = 512

    /// Nil when nothing on this system can check a password without root.
    public static var path: String? {
        #if os(Linux)
        let system = ["/usr/sbin/unix_chkpwd", "/sbin/unix_chkpwd", "/usr/bin/unix_chkpwd"]
        #else
        let system: [String] = []
        #endif
        return (system + cdeInstallationTops.map { $0 + "/bin/dtcheckpass" }).first { path in
            var info = stat()
            // Without the bit it would only say that every password is wrong.
            return stat(path, &info) == 0 && info.st_mode & (S_ISUID | S_ISGID) != 0 && access(path, X_OK) == 0
        }
    }

    /// The program `dtcheckpass`, which is setuid root.
    public static func main(_ arguments: [String]) -> Int32 {
        let user = getuid()
        guard arguments.count == 3, ["nullok", "nonull"].contains(arguments[2]), isatty(0) == 0 else {
            logToSystem(LOG_NOTICE, "dtcheckpass was started by hand (uid \(user))")
            return PAMStatus.systemError.rawValue
        }
        // Everybody asks only for themselves.
        guard let name = getpwuid(user)?.pointee.pw_name.map({ String(cString: $0) }), name == arguments[1],
              let account = UnixAccounts.system.find(name), account.uid == user else {
            return PAMStatus.permissionDenied.rawValue
        }
        let password = read(from: 0)
        // The hash is read: nothing else needs the privileges.
        guard setgid(getgid()) == 0, setuid(user) == 0 else { return PAMStatus.systemError.rawValue }
        guard let password else { return PAMStatus.authenticationError.rawValue }
        let status = check(password, hash: account.hash, allowsEmpty: arguments[2] == "nullok")
        if status == .authenticationError {
            logToSystem(LOG_NOTICE, "password check failed for user \(name)")
            sleep(1) // against guessing
        }
        return status.rawValue
    }

    static func check(_ password: String, hash: String?, allowsEmpty: Bool) -> PAMStatus {
        guard let hash else { return .authInfoUnavailable }
        if hash.isEmpty { return allowsEmpty && password.isEmpty ? .success : .authenticationError }
        return PasswordHash.matches(password, hash: hash) ? .success : .authenticationError
    }

    /// Up to the zero; nil when it is too long or no text.
    static func read(from descriptor: Int32) -> String? {
        var bytes = [UInt8](repeating: 0, count: maximumLength + 1)
        defer { bytes.withUnsafeMutableBytes { explicit_bzero($0.baseAddress!, $0.count) } }
        var count = 0
        while count < bytes.count, !bytes[..<count].contains(0) {
            let more = bytes.withUnsafeMutableBytes { Self.receive(descriptor, $0.baseAddress! + count, $0.count - count) }
            if more < 0, errno == EINTR { continue }
            guard more > 0 else { break }
            count += more
        }
        let text = bytes[..<count].prefix { $0 != 0 }
        return text.count <= maximumLength ? String(validating: text, as: UTF8.self) : nil
    }

    private static func receive(_ descriptor: Int32, _ buffer: UnsafeMutableRawPointer, _ count: Int) -> Int {
        #if canImport(Musl)
        Musl.read(descriptor, buffer, count)
        #else
        Glibc.read(descriptor, buffer, count)
        #endif
    }
}
