// Замества частта от libXau, която auth.c ползва:
// XauWriteAuth, XauReadAuth, XauLockAuth, XauUnlockAuth.
//
// Формат на Xauthority файла (big-endian):
//   CARD16 family, ARRAY8 address, ARRAY8 number, ARRAY8 name, ARRAY8 data
//   (ARRAY8 = CARD16 дължина + байтове), записите следват един след друг.

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

public enum XauthFile {
    public static func encode(_ a: XAuth) -> [UInt8] {
        var w = XdmcpWriter()
        w.writeCard16(a.family)
        w.writeArray8(a.address)
        w.writeArray8(a.number)
        w.writeArray8(a.name)
        w.writeArray8(a.data)
        return w.bytes
    }

    /// XauReadAuth в цикъл: чете записи до първия непълен или до края.
    public static func decodeAll(_ bytes: [UInt8]) -> [XAuth] {
        var r = XdmcpReader(bytes)
        var out: [XAuth] = []
        while let family = r.readCard16(), let address = r.readArray8(),
              let number = r.readArray8(), let name = r.readArray8(), let data = r.readArray8() {
            out.append(XAuth(family: family, address: address, number: number, name: name, data: data))
        }
        return out
    }

    /// nil, ако файлът не може да се прочете.
    public static func read(path: String) -> [XAuth]? {
        readFileBytes(path).map(decodeAll)
    }
}

/// Записва всички байтове (повтаря при EINTR и частичен запис).
@discardableResult
func writeBytes(fd: Int32, _ bytes: [UInt8]) -> Bool {
    var off = 0
    while off < bytes.count {
        let n = bytes.withUnsafeBytes { write(fd, $0.baseAddress! + off, bytes.count - off) }
        if n < 0 {
            if errno == EINTR { continue }
            return false
        }
        off += n
    }
    return true
}

/// mkstemp: създава файла (0600) с уникално име и връща пътя му.
func makeTemporaryFile(template: String) -> String? {
    var bytes = Array(template.utf8CString)
    let fd = mkstemp(&bytes)
    guard fd >= 0 else { return nil }
    close(fd)
    return String(cString: bytes)
}

@usableFromInline func xauSleep(_ seconds: Int) { if seconds > 0 { _ = sleep(UInt32(seconds)) } }
