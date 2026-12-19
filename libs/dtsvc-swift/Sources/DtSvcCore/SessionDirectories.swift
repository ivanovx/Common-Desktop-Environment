// ~/.dt and the directory of the session in it (DtSvc SmCreateDirs.c).

import Foundation

public enum SessionDirectories {
    public static let sessions = "sessions"
    public static let display = "display"

    /// mkdir 0000 and chmod 0755, so no other mode is ever visible.
    public static func make(_ path: String) -> Bool {
        guard mkdir(path, 0) == 0 else { return false }
        _ = chmod(path, 0o755)
        return true
    }

    /// Creates ~/.dt, ~/.dt/types and ~/.dt/tmp, and returns the session
    /// directory: the one that `restoreDirectory` (_DT_RESTORE_DIR on the root
    /// window) names, else an existing display directory (~/.dt/<host>:<n>,
    /// from CDE 1.0), else ~/.dt/sessions.
    public static func create(home: String, displayName: String?, restoreDirectory: String?) -> String? {
        let dt = home + "/.dt"
        if !fileExists(dt) && !make(dt) { return nil }
        for sub in ["/types", "/tmp"] where !fileExists(dt + sub) { _ = make(dt + sub) }

        let own = displayName.flatMap(displayDirectory).map { dt + "/" + $0 }
        if restoreDirectory != sessions, let own {
            if fileExists(own) || (restoreDirectory == display && make(own)) { return own }
        }
        let generic = dt + "/" + sessions
        return fileExists(generic) || make(generic) ? generic : nil
    }

    /// `GetDisplayName`: short host name plus ":<n>", at most 14 bytes.
    public static func displayDirectory(_ displayName: String) -> String? {
        guard let colon = displayName.firstIndex(of: ":") else { return nil }
        var host = HostNames.short(String(displayName[..<colon]))
        if host.isEmpty || host == "unix" || host == "local" { host = String(decoding: HostNames.local.utf8.prefix(24), as: UTF8.self) }
        var number = HostNames.short(String(displayName[colon...]))
        if number.utf8.count + host.utf8.count > 14 {
            while number.utf8.count > 12 { number.removeLast() }
            while host.utf8.count + number.utf8.count > 14 && !host.isEmpty { host.removeLast() }
        }
        return host + number
    }
}
