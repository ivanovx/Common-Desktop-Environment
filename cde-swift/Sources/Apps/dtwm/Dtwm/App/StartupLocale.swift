#if canImport(Glibc)
import Glibc
#endif

enum StartupLocale {
    static func configure(language: String? = nil) {
        // Equivalent to setlocale(LC_ALL, ""). Force the environment lookup before any CDE resources
        // or translated menu strings are loaded.
        if let language {
            _ = language.withCString { setlocale(LC_ALL, $0) }
            _ = language.withCString { setlocale(LC_MESSAGES, $0) }
        } else {
            _ = "".withCString { setlocale(LC_ALL, $0) }
            _ = "".withCString { setlocale(LC_MESSAGES, $0) }
        }
    }
}
