import CPAM
#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// Процесът е с права, които извикващият няма (setuid, setgid, capabilities):
/// средата му не е за доверяване.
var isPrivilegedExecution: Bool {
    #if os(Linux)
    getauxval(UInt(AT_SECURE)) != 0
    #else
    issetugid() != 0
    #endif
}

func environmentValue(_ name: String) -> String? {
    guard let value = getenv(name), value.pointee != 0 else { return nil }
    return String(cString: value)
}

var edsInstallationTops: [String] {
    var tops = ["/usr/dt", "/usr/local/dt"]
    if !isPrivilegedExecution, let top = environmentValue("EDS_INSTALLATION_TOP"), !tops.contains(top) {
        tops.insert(top, at: 0)
    }
    return tops
}

func fileExists(_ path: String) -> Bool { access(path, F_OK) == 0 }

func isDirectory(_ path: String) -> Bool {
    var info = stat()
    return stat(path, &info) == 0 && info.st_mode & S_IFMT == S_IFDIR
}

func readText(_ path: String) -> String? {
    let fd = open(path, O_RDONLY | O_CLOEXEC)
    guard fd >= 0 else { return nil }
    defer { close(fd) }
    var bytes: [UInt8] = []
    var chunk = [UInt8](repeating: 0, count: 16384)
    while true {
        let count = read(fd, &chunk, chunk.count)
        if count < 0 && errno == EINTR { continue }
        if count < 0 { return nil }
        if count == 0 { break }
        bytes += chunk[0..<count]
    }
    return String(decoding: bytes, as: UTF8.self)
}

/// Файлът (след символните връзки) и всичко над него е на root и никой друг не
/// може да пише там.
func requireTrustedPath(_ path: String) throws {
    guard let resolved = realpath(path, nil) else { throw PAMStatus.openError }
    defer { free(resolved) }
    var current = String(cString: resolved)
    while true {
        var info = stat()
        guard lstat(current, &info) == 0 else { throw PAMStatus.openError }
        guard info.st_uid == 0, info.st_mode & 0o022 == 0 else {
            logToSystem(LOG_ERR, "\(current) is not owned by root or is writable by others; refusing \(path)")
            throw PAMStatus.permissionDenied
        }
        guard current != "/", let slash = current.lastIndex(of: "/") else { return }
        current = slash == current.startIndex ? "/" : String(current[..<slash])
    }
}

func logToSystem(_ priority: Int32, _ text: String) {
    cpam_syslog(priority | 10 << 3, "pam-swift: " + text)   // LOG_AUTHPRIV
}
