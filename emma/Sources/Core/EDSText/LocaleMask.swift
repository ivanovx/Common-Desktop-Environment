#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// The LC_..._MASK macros of locale.h, which Swift does not import.
enum LocaleMask {
    static let time = mask(LC_TIME), all = [LC_CTYPE, LC_NUMERIC, LC_TIME, LC_MONETARY].map(mask).reduce(0, |)

    private static func mask(_ category: some BinaryInteger) -> Int32 {
        // On FreeBSD LC_ALL is 0 and the masks begin with the category after it.
        #if os(FreeBSD)
        return 1 << (Int32(category) - 1)
        #else
        return 1 << Int32(category)
        #endif
    }
}
