// Порт на dtlogin/dpylist.c.
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// Буфер за езика (до 50 байта + NUL) в памет, споделена между процесите.
final class SharedLanguage {
    static let capacity = ResourceLoader.languageSize + 1
    private let base: UnsafeMutableRawPointer

    init?() {
        guard let p = mmap(nil, SharedLanguage.capacity, PROT_READ | PROT_WRITE,
                           MAP_SHARED | MAP_ANONYMOUS, -1, 0),
              p != UnsafeMutableRawPointer(bitPattern: -1) else { return nil }
        memset(p, 0, SharedLanguage.capacity)
        base = p
    }

    var value: String {
        get { String(cString: base.assumingMemoryBound(to: CChar.self)) }
        set {
            let bytes = Array(newValue.utf8.prefix(ResourceLoader.languageSize))
            let dst = base.assumingMemoryBound(to: UInt8.self)
            for (i, b) in bytes.enumerated() { dst[i] = b }
            dst[bytes.count] = 0
        }
    }

    deinit { munmap(base, SharedLanguage.capacity) }
}
