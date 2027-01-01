// Порт на dtlogin/access.c.
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

public struct AccessEntry: Equatable {
    public enum Matcher: Equatable {
        case alias(String)                       // "%име"
        case pattern(String)                     // съдържа * или ?
        case address(type: UInt16, address: [UInt8])
    }
    public var matcher: Matcher
    public var notAllowed = false
    public var chooser = false
    public var hosts: [AccessHost] = []
}
