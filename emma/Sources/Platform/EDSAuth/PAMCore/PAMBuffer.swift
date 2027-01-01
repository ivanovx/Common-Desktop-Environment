import CPAM
#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// C низ, чийто адрес се дава на модулите. Изчиства се при освобождаване.
final class PAMBuffer {
    let pointer: UnsafeMutablePointer<CChar>
    private let size: Int

    init(_ text: String) {
        let bytes = text.utf8.prefix { $0 != 0 }
        size = bytes.count + 1
        pointer = .allocate(capacity: size)
        for (index, byte) in bytes.enumerated() { pointer[index] = CChar(bitPattern: byte) }
        pointer[size - 1] = 0
    }

    init(copying text: UnsafePointer<CChar>) {
        size = strlen(text) + 1
        pointer = .allocate(capacity: size)
        pointer.update(from: text, count: size)
    }

    var text: String { String(cString: pointer) }

    deinit {
        explicit_bzero(pointer, size)
        pointer.deallocate()
    }
}
