// Порт на dtlogin/vgproto.h.
// Оригинал: (c) 1987-1989 Hewlett-Packard, LGPL-2.0-or-later (производно произведение).

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// От екрана към демона.
public enum GreeterResponse: Equatable {
    case exit, message, hostname, expiredPassword, clear
    case challenge(String)
    case language(String)
}
