/// The system the desktop is built for; it picks the defines of the
/// session scripts, as configure did.
public enum Platform: String {
    case linux, freebsd

    public static var host: Platform {
        #if os(FreeBSD)
        return .freebsd
        #else
        return .linux
        #endif
    }
}
