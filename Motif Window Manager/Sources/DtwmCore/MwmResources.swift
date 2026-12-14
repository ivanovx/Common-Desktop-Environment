import Foundation

public struct MwmResources: Sendable {
    public enum FocusPolicy: String, Sendable {
        case explicit
        case pointer
    }

    public enum ColormapPolicy: String, Sendable {
        case keyboard
        case pointer
    }

    public var keyboardFocusPolicy = FocusPolicy.explicit
    public var colormapFocusPolicy = ColormapPolicy.keyboard
    public var autoRaiseDelay = 0
    public var focusAutoRaise = false
    public var autoKeyFocus = true
    public var deiconifyKeyFocus = true
    public var enforceKeyFocus = true
    public var raiseKeyFocus = false
    public var startupKeyFocus = true
    public var clientAutoPlace = true
    public var interactivePlacement = false
    public var iconAutoPlace = true
    public var useIconBox = false
    public var moveOpaque = true
    public var showFeedback = true
    public var limitResize = true
    public var resizeCursors = true
    public var lowerOnIconify = true
    public var positionOnScreen = true
    public var positionIsFrame = false
    public var multiScreen = false
    public var configFile: String?
    public var rootMenu = "DefaultRootMenu"
    public var windowMenu = "DefaultWindowMenu"
    public var keyBindings = "DefaultKeyBindings"
    public var buttonBindings = "DefaultButtonBindings"
    public var bitmapDirectory: String?
    public var iconPlacement = "left bottom"
    public var iconPlacementMargin = 0
    public var maximumMaximumSize: (width: Int, height: Int)?
    public var iconImageMinimum: (width: Int, height: Int)?
    public var iconImageMaximum: (width: Int, height: Int)?
    public var screenNames: [Int: String] = [:]

    public init() {}

    public mutating func merge(_ database: String) {
        for rawLine in database.split(whereSeparator: \.isNewline) {
            let text = rawLine.trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty, !text.hasPrefix("!"), let colon = text.firstIndex(of: ":") else {
                continue
            }
            let path = String(text[..<colon]).lowercased()
            let name = path.split(whereSeparator: { $0 == "." || $0 == "*" }).last.map(String.init) ?? path
            let value = String(text[text.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            apply(name: name, value: value, path: path)
        }
    }

    public mutating func merge(environment: [String: String]) {
        if let file = environment["MWMRC"] { configFile = file }
        if let display = environment["DISPLAY"], let screen = display.split(separator: ".").last {
            screenNames[Int(screen) ?? 0] = display
        }
    }

    public func value(_ key: String) -> String? {
        switch key.lowercased() {
        case "keyboardfocuspolicy": return keyboardFocusPolicy.rawValue
        case "colormapfocuspolicy": return colormapFocusPolicy.rawValue
        case "configfile": return configFile
        case "rootmenu": return rootMenu
        case "windowmenu": return windowMenu
        case "keybindings": return keyBindings
        case "buttonbindings": return buttonBindings
        case "bitmapdirectory": return bitmapDirectory
        case "iconplacement": return iconPlacement
        default: return nil
        }
    }

    private mutating func apply(name: String, value: String, path: String) {
        let lower = value.lowercased()
        let boolean = ["true", "yes", "on", "1"].contains(lower)
        switch name {
        case "keyboardfocuspolicy":
            keyboardFocusPolicy = lower == "pointer" ? .pointer : .explicit
        case "colormapfocuspolicy":
            colormapFocusPolicy = lower == "pointer" ? .pointer : .keyboard
        case "autofocus", "autokeyfocus": autoKeyFocus = boolean
        case "deiconifykeyfocus": deiconifyKeyFocus = boolean
        case "enforcekeyfocus": enforceKeyFocus = boolean
        case "raisekeyfocus": raiseKeyFocus = boolean
        case "startupkeyfocus": startupKeyFocus = boolean
        case "focusautoraise": focusAutoRaise = boolean
        case "aut raisedelay", "autoraise delay", "autoraisedelay": autoRaiseDelay = max(0, Int(value) ?? 0)
        case "clientautoplace": clientAutoPlace = boolean
        case "interactiveplacement": interactivePlacement = boolean
        case "iconautoplace": iconAutoPlace = boolean
        case "useiconbox": useIconBox = boolean
        case "moveopaque": moveOpaque = boolean
        case "showfeedback": showFeedback = boolean
        case "limitresize": limitResize = boolean
        case "resizecursors": resizeCursors = boolean
        case "loweroniconify": lowerOnIconify = boolean
        case "positiononscreen": positionOnScreen = boolean
        case "positionisframe": positionIsFrame = boolean
        case "multiscreen": multiScreen = boolean
        case "configfile": configFile = expandPath(value)
        case "rootmenu": rootMenu = value
        case "windowmenu": windowMenu = value
        case "keybindings": keyBindings = value
        case "buttonbindings": buttonBindings = value
        case "bitmapdirectory": bitmapDirectory = expandPath(value)
        case "iconplacement": iconPlacement = lower
        case "iconplacementmargin": iconPlacementMargin = max(0, Int(value) ?? 0)
        case "maximummaximumsize": maximumMaximumSize = parseSize(value)
        case "iconimageminimum": iconImageMinimum = parseSize(value)
        case "iconimagemaximum": iconImageMaximum = parseSize(value)
        case "screens":
            for component in value.split(whereSeparator: { $0 == "," || $0.isWhitespace }).enumerated() {
                screenNames[component.offset] = String(component.element)
            }
        case "screenlist":
            screenNames = Dictionary(uniqueKeysWithValues:
                value.split(whereSeparator: { $0 == "," || $0.isWhitespace }).enumerated().map {
                    ($0.offset, String($0.element))
                }
            )
        default:
            if path.contains("screen"), let screen = path.compactMap({ $0.wholeNumberValue }).first {
                screenNames[screen] = value
            }
        }
    }

    private func parseSize(_ value: String) -> (width: Int, height: Int)? {
        let values = value.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        guard values.count >= 2 else { return nil }
        return (max(1, values[0]), max(1, values[1]))
    }

    private func expandPath(_ value: String) -> String {
        guard value.hasPrefix("~") else { return value }
        return FileManager.default.homeDirectoryForCurrentUser.path
            + value.dropFirst()
    }
}
