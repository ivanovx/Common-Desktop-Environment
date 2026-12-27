import Foundation

/// The system the desktop is built for; it picks the defines of the
/// session scripts, as configure did.
public enum Platform: String, CaseIterable {
    case linux, freebsd, openbsd, netbsd, solaris, other

    public static var host: Platform {
        #if os(Linux)
        return .linux
        #elseif os(FreeBSD)
        return .freebsd
        #elseif os(OpenBSD)
        return .openbsd
        #else
        var name = utsname()
        uname(&name)
        let system = withUnsafeBytes(of: &name.sysname) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        switch system {
        case "NetBSD": return .netbsd
        case "SunOS": return .solaris
        default: return .other
        }
        #endif
    }

    public var isBSD: Bool { [.freebsd, .openbsd, .netbsd].contains(self) }
}
