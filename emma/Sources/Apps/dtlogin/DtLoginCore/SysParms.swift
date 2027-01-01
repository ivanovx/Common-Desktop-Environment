// Порт на dtlogin/fontpath.c.
// Оригинал: (c) 1993-2012 The Open Group, LGPL-2.0-or-later (производно произведение).

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// GetSysParms: TZ, FONT_PATH_HEAD и FONT_PATH_TAIL от файла sysParmsFile
/// (подразбиране /etc/TIMEZONE). Само абсолютен път.
public struct SysParms: Equatable {
    public var timeZone: String?
    public var fontPathHead: String?
    public var fontPathTail: String?

    public static func read(path: String?, logger: Logger? = nil) -> SysParms {
        var result = SysParms()
        guard let path = path, path.hasPrefix("/"), let bytes = readFileBytes(path) else {
            logger?.debug("(GetSysParms) Can't open sys parms file\n")
            return result
        }
        logger?.debug("(GetSysParms) Reading sys parms file\n")

        let text = String(decoding: bytes, as: UTF8.self)
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(line)
            let trimmed = line.drop(while: { ($0.asciiValue ?? 255) <= 32 })
            if trimmed.isEmpty || trimmed.first == "#" { continue }

            if result.timeZone == nil { result.timeZone = value(after: "TZ=", in: line) }
            if result.fontPathHead == nil {
                result.fontPathHead = value(after: "FONT_PATH_HEAD=", in: line)
            }
            if result.fontPathTail == nil {
                result.fontPathTail = value(after: "FONT_PATH_TAIL=", in: line)
            }
        }
        return result
    }

    private static func isDelimiter(_ c: Character) -> Bool { c == ";" || c == " " || c == "\t" }

    /// strstr + strtok(.., "; \t"): първата дума след ключа.
    private static func value(after key: String, in line: String) -> String? {
        var i = line.startIndex
        while i < line.endIndex {
            if line[i...].hasPrefix(key) {
                let rest = line[line.index(i, offsetBy: key.count)...]
                let token = rest.drop(while: isDelimiter).prefix(while: { !isDelimiter($0) })
                return token.isEmpty ? nil : String(token)
            }
            i = line.index(after: i)
        }
        return nil
    }
}
