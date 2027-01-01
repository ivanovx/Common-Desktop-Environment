import Foundation
#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// Reads /proc and /sys of Linux; the tests give another root.
struct SystemFiles: Sendable {
    var root = ""

    /// The start of a file, up to 16 KB: longer command lines are cut.
    func bytes(_ path: String) -> [UInt8]? {
        let descriptor = open(root + path, O_RDONLY | O_CLOEXEC)
        guard descriptor >= 0 else { return nil }
        defer { close(descriptor) }
        var failed = false
        let result = [UInt8](unsafeUninitializedCapacity: 16_384) { buffer, count in
            while count < buffer.count {
                let read = read(descriptor, buffer.baseAddress! + count, buffer.count - count)
                if read < 0, errno == EINTR { continue }
                // A process that has just ended.
                if read < 0 { failed = true }
                guard read > 0 else { break }
                count += read
            }
        }
        return failed ? nil : result
    }

    func text(_ path: String) -> String? { bytes(path).map { String(decoding: $0, as: UTF8.self) } }

    func word(_ path: String) -> String? { text(path)?.trimmingCharacters(in: .whitespacesAndNewlines) }

    func number(_ path: String) -> Int? { word(path).flatMap { Int($0) } }

    func names(_ path: String) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: root + path)) ?? []).sorted()
    }
}
