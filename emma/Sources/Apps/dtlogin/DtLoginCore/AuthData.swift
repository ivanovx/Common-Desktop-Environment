// Замества dtlogin/genauth.c (GenerateAuthData, InitCryptoKey)
//
// СЪЗНАТЕЛНО НЕ Е 1:1 порт. Старият код сеяше слаб генератор с времето и
// pid (или DES от XDMCP wrapper-а), а при грешка тихо падаше към time().
// Бисквитките за X автентикация трябва да са непредвидими, затова тук се чете
// директно от ядрото (/dev/urandom, работи на Linux и BSD). Грешка не се
// скрива: хвърля се изключение и извикващият решава.

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

public enum AuthDataError: Error, Equatable {
    case cannotOpenRandomDevice(errno: Int32)
    case readFailed(errno: Int32)
    case randomDeviceEnded
}

public func generateAuthData(count: Int) throws -> [UInt8] {
    precondition(count >= 0)
    let fd = open("/dev/urandom", O_RDONLY)
    guard fd >= 0 else { throw AuthDataError.cannotOpenRandomDevice(errno: errno) }
    defer { close(fd) }

    var buffer = [UInt8](repeating: 0, count: count)
    var filled = 0
    while filled < count {
        let n = buffer.withUnsafeMutableBytes { raw in
            read(fd, raw.baseAddress! + filled, count - filled)
        }
        if n < 0 {
            if errno == EINTR { continue }
            throw AuthDataError.readFailed(errno: errno)
        }
        if n == 0 { throw AuthDataError.randomDeviceEnded }
        filled += n
    }
    return buffer
}
