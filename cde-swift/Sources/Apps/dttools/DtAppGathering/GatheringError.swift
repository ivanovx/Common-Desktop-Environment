#if canImport(Glibc)
import Glibc
#endif

public struct GatheringError: Error, CustomStringConvertible {
    public var description: String
    init(_ what: String) { description = what + ": " + String(cString: strerror(errno)) }
    init(text: String) { description = text }
}
