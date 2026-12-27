import DtLoginCore
import DtPanelCore
import MotifGraphics
#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

struct ChooserArguments: Equatable {
    /// Адресът и портът на dtlogin за отговора.
    var manager: (address: [UInt8], port: UInt16)?
    var client: [UInt8] = []
    var connectionType: UInt16 = 0
    var hosts: [String] = []

    static func == (a: Self, b: Self) -> Bool {
        a.manager?.address == b.manager?.address && a.manager?.port == b.manager?.port && a.client == b.client
            && a.connectionType == b.connectionType && a.hosts == b.hosts
    }

    static func bytes(hex: String) -> [UInt8]? {
        let digits = Array(hex)
        guard digits.count % 2 == 0, !digits.isEmpty else { return nil }
        var out: [UInt8] = []
        for i in stride(from: 0, to: digits.count, by: 2) {
            guard let byte = UInt8(String(digits[i...i + 1]), radix: 16) else { return nil }
            out.append(byte)
        }
        return out
    }

    init(_ arguments: [String]) {
        var i = arguments.startIndex
        func value() -> String { i += 1; return i < arguments.count ? arguments[i] : "" }
        while i < arguments.count {
            switch arguments[i] {
            case "-xdmaddress":
                // семейство (2), порт (2), IPv4 адрес (4)
                if let bytes = Self.bytes(hex: value()), bytes.count == 8, bytes[0] == 0, bytes[1] == UInt8(AF_INET) {
                    manager = (Array(bytes[4...]), UInt16(bytes[2]) << 8 | UInt16(bytes[3]))
                }
            case "-clientaddress": client = Self.bytes(hex: value()) ?? []
            case "-connectionType": connectionType = UInt16(value()) ?? 0
            case "-render", "-size": _ = value()
            default: hosts.append(arguments[i])
            }
            i += 1
        }
    }
}
