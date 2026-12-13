import Foundation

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

// MARK: - FpRecord -> типизиран запис

/// Превръща суровите записи в типизирани. Невалидна стойност = предупреждение + стойност по подразбиране
/// (същото поведение като `InitializeField` в DataBaseLoad.c).
enum FpTyped {
    typealias Diag = [FpDiagnostic]

    private static func get<T>(_ rec: FpRecord, _ key: String, _ diag: inout Diag,
                               parse: (String) -> T?) -> T? {
        guard let raw = rec.value(key) else { return nil }
        if let v = parse(raw) { return v }
        diag.append(.init(.error, "Невалидна стойност на \(key) -- \(raw)",
                          source: rec.source, line: rec.line))
        return nil
    }

    private static func help(_ rec: FpRecord) -> HelpInfo {
        HelpInfo(string: rec.value("HELP_STRING"), volume: rec.value("HELP_VOLUME"),
                 topic: rec.value("HELP_TOPIC"))
    }

    static func panel(_ r: FpRecord, _ d: inout Diag) -> PanelSpec {
        var p = PanelSpec(name: r.name)
        p.geometry = get(r, "PANEL_GEOMETRY", &d, parse: XGeometry.parse)
        p.displayHandles = get(r, "DISPLAY_HANDLES", &d, parse: FpFieldParser.bool) ?? true
        p.displayMenu = get(r, "DISPLAY_MENU", &d, parse: FpFieldParser.bool) ?? true
        p.displayMinimize = get(r, "DISPLAY_MINIMIZE", &d, parse: FpFieldParser.bool) ?? true
        p.resolution = get(r, "RESOLUTION", &d, parse: FpFieldParser.resolution) ?? .matchDisplay
        p.controlBehavior = get(r, "CONTROL_BEHAVIOR", &d, parse: FpFieldParser.controlBehavior) ?? .doubleClick
        p.displayControlLabels = get(r, "DISPLAY_CONTROL_LABELS", &d, parse: FpFieldParser.bool) ?? false
        p.subpanelUnpost = get(r, "SUBPANEL_UNPOST", &d, parse: FpFieldParser.bool) ?? true
        p.locked = get(r, "LOCKED", &d, parse: FpFieldParser.bool) ?? false
        p.help = help(r)
        return p
    }

    static func box(_ r: FpRecord, _ d: inout Diag) -> BoxSpec {
        var b = BoxSpec(name: r.name)
        b.containerName = r.value("CONTAINER_NAME") ?? ""
        b.positionHints = get(r, "POSITION_HINTS", &d, parse: FpFieldParser.positionHints) ?? 0
        b.locked = get(r, "LOCKED", &d, parse: FpFieldParser.bool) ?? false
        b.delete = get(r, "DELETE", &d, parse: FpFieldParser.bool) ?? false
        b.help = help(r)
        return b
    }

    static func subpanel(_ r: FpRecord, _ d: inout Diag) -> SubpanelSpec {
        var s = SubpanelSpec(name: r.name)
        s.containerName = r.value("CONTAINER_NAME") ?? ""
        s.controlInstall = get(r, "CONTROL_INSTALL", &d, parse: FpFieldParser.bool) ?? true
        s.title = r.value("TITLE")
        s.locked = get(r, "LOCKED", &d, parse: FpFieldParser.bool) ?? false
        s.delete = get(r, "DELETE", &d, parse: FpFieldParser.bool) ?? false
        s.help = help(r)
        return s
    }

    static func switchRecord(_ r: FpRecord, _ d: inout Diag) -> SwitchSpec {
        var s = SwitchSpec(name: r.name)
        s.containerName = r.value("CONTAINER_NAME") ?? ""
        s.positionHints = get(r, "POSITION_HINTS", &d, parse: FpFieldParser.positionHints) ?? 0
        s.numberOfRows = get(r, "NUMBER_OF_ROWS", &d, parse: FpFieldParser.int) ?? 2
        s.locked = get(r, "LOCKED", &d, parse: FpFieldParser.bool) ?? false
        s.delete = get(r, "DELETE", &d, parse: FpFieldParser.bool) ?? false
        s.help = help(r)
        return s
    }

    /// `nil` ако CONTAINER_TYPE липсва/е невалиден – такъв контрол не може да бъде поставен никъде.
    static func control(_ r: FpRecord, _ d: inout Diag) -> ControlSpec? {
        var c = ControlSpec(name: r.name)
        guard let rawCT = r.value("CONTAINER_TYPE"),
              let ct = FpFieldParser.containerType(rawCT) else {
            d.append(.init(.error, "CONTROL \(r.name): липсва или е невалиден CONTAINER_TYPE",
                           source: r.source, line: r.line))
            return nil
        }
        c.containerType = ct
        c.containerName = r.value("CONTAINER_NAME") ?? ""
        c.type = get(r, "TYPE", &d, parse: FpFieldParser.controlType) ?? .icon
        c.positionHints = get(r, "POSITION_HINTS", &d, parse: FpFieldParser.positionHints) ?? 0
        c.icon = r.value("ICON")
        c.alternateIcon = r.value("ALTERNATE_ICON")
        c.label = r.value("LABEL")
        c.pushAction = get(r, "PUSH_ACTION", &d, parse: FpFieldParser.action)
        c.pushAnimation = r.value("PUSH_ANIMATION")
        c.dropAction = get(r, "DROP_ACTION", &d, parse: FpFieldParser.action)
        c.dropAnimation = r.value("DROP_ANIMATION")
        c.pushRecall = get(r, "PUSH_RECALL", &d, parse: FpFieldParser.bool) ?? false
        c.monitorType = get(r, "MONITOR_TYPE", &d, parse: FpFieldParser.monitorType) ?? .none
        c.clientName = r.value("CLIENT_NAME")
        c.clientGeometry = get(r, "CLIENT_GEOMETRY", &d, parse: XGeometry.parse)
        c.fileName = r.value("FILE_NAME")
        c.dateFormat = r.value("DATE_FORMAT")
        c.locked = get(r, "LOCKED", &d, parse: FpFieldParser.bool) ?? false
        c.delete = get(r, "DELETE", &d, parse: FpFieldParser.bool) ?? false
        c.help = help(r)
        return c
    }

    /// ANIMATION запис: повтарящо се поле `ANIMATION <икона> [<забавяне ms>]`.
    static func animation(_ r: FpRecord) -> Animation {
        var frames: [AnimationFrame] = []
        for raw in r.values("ANIMATION") {
            let t = FpFieldParser.tokenize(raw)
            guard let image = t.first else { continue }
            let delay = t.count > 1 ? (FpFieldParser.int(t[1]) ?? 0) : 0
            frames.append(AnimationFrame(image: image, delayMs: delay))
        }
        return Animation(name: r.name, frames: frames)
    }
}
