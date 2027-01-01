#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

extension SystemFiles {
    func exists(_ path: String) -> Bool { access(root + path, F_OK) == 0 }
}
