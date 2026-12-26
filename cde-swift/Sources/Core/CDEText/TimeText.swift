#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// Dates and times as text, by strftime of the C library.
///
/// DateFormatter would load the locale data of ICU: 20 MB of private memory
/// in the window manager, for the clock alone.
public enum TimeText {
    public enum Language: Sendable {
        /// English names, the same everywhere: files and logs.
        case posix
        /// LC_TIME of the user.
        case user
    }

    // Locales are never freed: there are two, for the life of the process.
    nonisolated(unsafe) private static let posixLocale = newlocale(timeMask, "C", nil)
    nonisolated(unsafe) private static let userLocale = newlocale(timeMask, "", nil) ?? posixLocale
    private static let timeMask = Int32(1) << Int32(LC_TIME)

    /// `seconds` since 1970 in local time, in a strftime `format`.
    public static func string(_ seconds: Double, _ format: String, _ language: Language = .posix) -> String {
        var parts = localTime(seconds)
        let locale = language == .user ? userLocale : posixLocale
        return withUnsafeTemporaryAllocation(of: CChar.self, capacity: 256) { buffer in
            let length = locale.map { strftime_l(buffer.baseAddress!, buffer.count, format, &parts, $0) }
                ?? strftime(buffer.baseAddress!, buffer.count, format, &parts)
            return String(decoding: UnsafeRawBufferPointer(start: buffer.baseAddress, count: length), as: UTF8.self)
        }
    }

    public static func localTime(_ seconds: Double) -> tm {
        var time = time_t(seconds.rounded(.down)), parts = tm()
        localtime_r(&time, &parts)
        return parts
    }
}
