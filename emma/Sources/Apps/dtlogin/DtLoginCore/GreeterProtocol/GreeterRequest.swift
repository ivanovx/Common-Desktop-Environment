// Порт на dtlogin/vgproto.h.
// Оригинал: (c) 1987-1989 Hewlett-Packard, LGPL-2.0-or-later (производно произведение).

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// От демона към екрана.
public enum GreeterRequest: Equatable {
    case exit
    case message(id: UInt16, text: String)
    case challenge(echo: Bool, id: UInt16, text: String, userName: String?)
    case hostname
    case expiredPassword
}
