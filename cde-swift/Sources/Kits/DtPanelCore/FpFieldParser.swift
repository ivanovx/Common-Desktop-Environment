/// Парсери на отделните полета – еквивалент на `Parse.c`
/// (StringToBoolean, StringToInt, StringToResolution, StringToAction, ...).
public enum FpFieldParser {

    /// StringToBoolean: "true"/"false" без значение на регистъра.
    public static func bool(_ s: String) -> Bool? {
        switch s.lowercased() {
        case "true": return true
        case "false": return false
        default: return nil
        }
    }

    /// StringToInt: само цифри (празен низ дава 0, както в C кода).
    public static func int(_ s: String) -> Int? {
        var v = 0
        for u in s.utf8 {
            guard u >= 48, u <= 57 else { return nil }
            v = v &* 10 &+ Int(u - 48)
        }
        return v
    }

    /// StringToPositionHints: `first` = 0, `last` = 100, иначе 0...100.
    public static func positionHints(_ s: String) -> Int? {
        let l = s.lowercased()
        let text = l == "first" ? "0" : (l == "last" ? "100" : l)
        guard let v = int(text), v >= 0, v <= 100 else { return nil }
        return v
    }

    public static func resolution(_ s: String) -> PanelResolution? {
        switch s.lowercased() {
        case "high": return .high
        case "medium": return .medium
        case "low": return .low
        case "match_display": return .matchDisplay
        default: return nil
        }
    }

    public static func controlBehavior(_ s: String) -> ControlBehavior? {
        switch s.lowercased() {
        case "double_click": return .doubleClick
        case "single_click": return .singleClick
        default: return nil
        }
    }

    public static func controlType(_ s: String) -> ControlType? { ControlType(rawValue: s.lowercased()) }
    public static func monitorType(_ s: String) -> MonitorType? { MonitorType(rawValue: s.lowercased()) }
    public static func containerType(_ s: String) -> ContainerType? { ContainerType(rawValue: s.uppercased()) }

    /// StringToAction: първият токен е името на действието, останалите са файлови аргументи.
    public static func action(_ s: String) -> PanelAction? {
        let tokens = tokenize(s)
        guard let first = tokens.first else { return nil }
        return PanelAction(name: first, arguments: Array(tokens.dropFirst()))
    }

    /// Разделя по интервали; поддържа "кавички" и `\` екраниране
    /// (опростен еквивалент на `_DtWmParseNextTokenC`).
    public static func tokenize(_ s: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        var inQuotes = false
        var hasToken = false
        var escape = false
        for ch in s {
            if escape {
                current.append(ch); escape = false; hasToken = true
            } else if ch == "\\" {
                escape = true
            } else if ch == "\"" {
                inQuotes.toggle(); hasToken = true
            } else if (ch == " " || ch == "\t") && !inQuotes {
                if hasToken { tokens.append(current); current = ""; hasToken = false }
            } else {
                current.append(ch); hasToken = true
            }
        }
        if hasToken { tokens.append(current) }
        return tokens
    }
}
