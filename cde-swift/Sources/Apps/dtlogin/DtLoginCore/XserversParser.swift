// Порт на разбора от dtlogin/file.c (ParseDisplay и помощните му функции)
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).
//
// Тази версия само РАЗБИРА ред от Xservers и връща резултата. Търсенето и
// обновяването на списъка с дисплеи (FindDisplayByName/NewDisplay) и логването
// остават за модула dpylist, когато бъде портнат.
//
// Разлики от C:
//  - "*" става "<hostname>:0" без gethostbyname() (DNS проверката само логваше)
//  - липсващо потребителско име след local_uid не води до четене на NULL
//  - getpwnam() е работа на извикващия: връща се само името

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

public struct DisplayType: Equatable {
    public enum Location: Equatable { case local, foreign }
    public enum Lifetime: Equatable { case permanent, transient }
    public enum Origin: Equatable { case fromFile, fromXDMCP }

    public var location: Location
    public var lifetime: Lifetime
    public var origin: Origin

    public init(location: Location, lifetime: Lifetime = .permanent, origin: Origin = .fromFile) {
        self.location = location
        self.lifetime = lifetime
        self.origin = origin
    }
}

public struct XserverEntry: Equatable {
    public var name: String
    public var displayClass: String?
    public var typeName: String
    public var type: DisplayType
    public var gettyLine: String?
    public var argv: [String]
    public var pseudoUser: String?
}

public enum XserversParser {
    /// splitIntoWords: думи, разделени с интервали; '#' започва коментар.
    public static func splitIntoWords(_ s: String) -> [String] {
        var words: [String] = []
        var current = ""
        for ch in s {
            if ch == "#" { break }
            if ch.isWhitespace {
                if !current.isEmpty { words.append(current); current = "" }
            } else {
                current.append(ch)
            }
        }
        if !current.isEmpty { words.append(current) }
        return words
    }

    private static func parseDisplayType(_ s: String)
        -> (type: DisplayType, usedDefault: Bool, parseUid: Bool)
    {
        switch s {
        case "local":     return (DisplayType(location: .local), false, false)
        case "local_uid": return (DisplayType(location: .local), false, true)
        case "foreign":   return (DisplayType(location: .foreign), false, false)
        default:          return (DisplayType(location: .local), true, false)
        }
    }

    private static func splitDevice(_ s: String) -> (String, String?) {
        guard let at = s.firstIndex(of: "@") else { return (s, nil) }
        return (String(s[..<at]), String(s[s.index(after: at)...]))
    }

    /// Разбира ред от Xservers. nil, ако липсва име или тип (C версията логва грешка).
    public static func parse(
        line: String,
        hostname: () -> String = XserversParser.currentHostname
    ) -> XserverEntry? {
        let args = splitIntoWords(line)
        guard args.count >= 2 else { return nil }

        var name = args[0]
        var (typeName, device) = splitDevice(args[1])
        var parsed = parseDisplayType(typeName)
        var displayClass: String? = nil
        var rest = args[2...]

        if name == "*" { name = hostname() + ":0" }

        // Ако args[1] не е тип, може да е клас, а типът да е в args[2].
        if parsed.usedDefault, args.count > 2 {
            var second = args[2]
            if device == nil { (second, device) = splitDevice(args[2]) }
            let p2 = parseDisplayType(second)
            parsed = p2
            if !p2.usedDefault {
                displayClass = args[1]
                typeName = second
                rest = args[3...]
            }
        }

        var pseudoUser: String? = nil
        if parsed.parseUid {
            pseudoUser = rest.first
            rest = rest.dropFirst()
        }

        var gettyLine: String? = (device?.isEmpty ?? true) ? nil : device
        if gettyLine == "None" || gettyLine == "none" { gettyLine = "??" }

        return XserverEntry(
            name: name,
            displayClass: displayClass,
            typeName: typeName,
            type: parsed.type,
            gettyLine: gettyLine,
            argv: Array(rest),
            pseudoUser: pseudoUser
        )
    }

    public static func currentHostname() -> String {
        var buf = [CChar](repeating: 0, count: 128)
        guard gethostname(&buf, 127) == 0 else { return "" }
        let bytes = buf.prefix(while: { $0 != 0 }).map { UInt8(bitPattern: $0) }
        return String(decoding: bytes, as: UTF8.self)
    }
}
