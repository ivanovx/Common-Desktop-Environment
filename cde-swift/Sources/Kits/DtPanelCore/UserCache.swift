import Foundation

/// Where the desktop keeps pictures that are ready to show.
public enum UserCache {
    /// ~/.cache/cde; nil when the user has no such directory, or the program
    /// runs with the rights of another user.
    public static let directory: String? = {
        guard getuid() == geteuid() else { return nil }
        func variable(_ name: String) -> String? { getenv(name).map { String(cString: $0) } }
        if let cache = variable("XDG_CACHE_HOME"), cache.hasPrefix("/") { return cache + "/cde" }
        guard let home = variable("HOME"), home.hasPrefix("/"), home != "/" else { return nil }
        return home + "/.cache/cde"
    }()

    /// A file name for `key`: FNV-1a, the same in every process, unlike Hasher.
    public static func name(for key: String) -> String {
        String(key.utf8.reduce(UInt64(0xcbf2_9ce4_8422_2325)) { ($0 ^ UInt64($1)) &* 0x0000_0100_0000_01b3 }, radix: 16)
    }
}
