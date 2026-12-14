import Foundation

public struct MwmContext: OptionSet, Hashable, Sendable {
    public let rawValue: Int

    public init(rawValue: Int) { self.rawValue = rawValue }

    public static let root = Self(rawValue: 1 << 0)
    public static let icon = Self(rawValue: 1 << 1)
    public static let window = Self(rawValue: 1 << 2)
    public static let frame = Self(rawValue: 1 << 3)
    public static let title = Self(rawValue: 1 << 4)
    public static let client = Self(rawValue: 1 << 5)
    public static let button = Self(rawValue: 1 << 6)
}

public enum MwmAction: Hashable, Sendable {
    case beep
    case circleDown
    case circleUp
    case exec(String)
    case focusColor
    case focusKey
    case goToWorkspace(String)
    case kill
    case lower
    case maximize
    case menu(String)
    case minimize
    case move
    case nextColormap
    case nextKey(Bool)
    case nextWorkspace
    case normalize
    case normalizeAndRaise
    case postWindowMenu
    case previousColormap
    case previousKey(Bool)
    case previousWorkspace
    case quit
    case raise
    case raiseLower
    case refresh
    case refreshWindow
    case resize
    case restart
    case restore
    case restoreAndRaise
    case separator
    case title
    case unknown(String, String?)
    case clientCommand(UInt32)
}

public struct MwmKeyBinding: Hashable, Sendable {
    public let key: String
    public let modifiers: UInt32
    public let contexts: MwmContext
    public let action: MwmAction
}

public struct MwmButtonBinding: Hashable, Sendable {
    public let button: Int
    public let modifiers: UInt32
    public let contexts: MwmContext
    public let onRelease: Bool
    public let action: MwmAction
}

public struct MwmMenuItem: Hashable, Sendable {
    public let label: String
    public let mnemonic: String?
    public let accelerator: String?
    public let action: MwmAction

    public init(label: String, mnemonic: String?, accelerator: String?, action: MwmAction) {
        self.label = label
        self.mnemonic = mnemonic
        self.accelerator = accelerator
        self.action = action
    }
}

public struct MwmMenu: Hashable, Sendable {
    public let name: String
    public let items: [MwmMenuItem]

    public init(name: String, items: [MwmMenuItem]) {
        self.name = name
        self.items = items
    }
}

public struct MwmConfiguration: Sendable {
    public let menus: [String: MwmMenu]
    public let keyBindings: [MwmKeyBinding]
    public let buttonBindings: [MwmButtonBinding]

    public init(
        menus: [String: MwmMenu],
        keyBindings: [MwmKeyBinding],
        buttonBindings: [MwmButtonBinding]
    ) {
        self.menus = menus
        self.keyBindings = keyBindings
        self.buttonBindings = buttonBindings
    }

    public static var builtin: MwmConfiguration {
        let rootMenu = MwmMenu(
            name: "DefaultRootMenu",
            items: [
                MwmMenuItem(label: "New Window", mnemonic: nil, accelerator: nil, action: .exec("xterm &")),
                MwmMenuItem(label: "Shuffle Up", mnemonic: nil, accelerator: nil, action: .circleUp),
                MwmMenuItem(label: "Shuffle Down", mnemonic: nil, accelerator: nil, action: .circleDown),
                MwmMenuItem(label: "Refresh", mnemonic: nil, accelerator: nil, action: .refresh),
                MwmMenuItem(label: "", mnemonic: nil, accelerator: nil, action: .separator),
                MwmMenuItem(label: "Restart", mnemonic: nil, accelerator: nil, action: .restart),
                MwmMenuItem(label: "Quit", mnemonic: nil, accelerator: nil, action: .quit),
            ]
        )
        let windowMenu = MwmMenu(
            name: "DefaultWindowMenu",
            items: [
                MwmMenuItem(label: "Restore", mnemonic: "R", accelerator: "Alt<Key>F5", action: .restore),
                MwmMenuItem(label: "Move", mnemonic: "M", accelerator: "Alt<Key>F7", action: .move),
                MwmMenuItem(label: "Size", mnemonic: "S", accelerator: "Alt<Key>F8", action: .resize),
                MwmMenuItem(label: "Minimize", mnemonic: "n", accelerator: "Alt<Key>F9", action: .minimize),
                MwmMenuItem(label: "Maximize", mnemonic: "x", accelerator: "Alt<Key>F10", action: .maximize),
                MwmMenuItem(label: "Lower", mnemonic: "L", accelerator: "Alt<Key>F3", action: .lower),
                MwmMenuItem(label: "", mnemonic: nil, accelerator: nil, action: .separator),
                MwmMenuItem(label: "Close", mnemonic: "C", accelerator: "Alt<Key>F4", action: .kill),
            ]
        )
        return MwmConfiguration(
            menus: [rootMenu.name: rootMenu, windowMenu.name: windowMenu],
            keyBindings: [
                MwmKeyBinding(key: "Tab", modifiers: 1 << 3, contexts: [.root, .icon, .window], action: .nextKey(false)),
                MwmKeyBinding(key: "Tab", modifiers: (1 << 3) | 1, contexts: [.root, .icon, .window], action: .previousKey(false)),
                MwmKeyBinding(key: "F3", modifiers: 1 << 3, contexts: .window, action: .lower),
                MwmKeyBinding(key: "F4", modifiers: 1 << 3, contexts: .window, action: .kill),
                MwmKeyBinding(key: "F5", modifiers: 1 << 3, contexts: .window, action: .restore),
                MwmKeyBinding(key: "F7", modifiers: 1 << 3, contexts: .window, action: .move),
                MwmKeyBinding(key: "F8", modifiers: 1 << 3, contexts: .window, action: .resize),
                MwmKeyBinding(key: "F9", modifiers: 1 << 3, contexts: .window, action: .minimize),
                MwmKeyBinding(key: "F10", modifiers: 1 << 3, contexts: .window, action: .maximize),
                MwmKeyBinding(key: "F11", modifiers: 1 << 3, contexts: .window, action: .previousColormap),
                MwmKeyBinding(key: "F12", modifiers: 1 << 3, contexts: .window, action: .nextColormap),
            ],
            buttonBindings: [
                MwmButtonBinding(button: 1, modifiers: 0, contexts: .frame, onRelease: false, action: .raise),
                MwmButtonBinding(button: 3, modifiers: 0, contexts: .root, onRelease: false, action: .menu("DefaultRootMenu")),
                MwmButtonBinding(button: 3, modifiers: 0, contexts: .frame, onRelease: false, action: .postWindowMenu),
            ]
        )
    }

    public static func load(userFile: URL? = nil, systemFile: URL? = nil) throws -> MwmConfiguration {
        var configuration = builtin
        for file in [systemFile, userFile].compactMap({ $0 }) {
            guard FileManager.default.fileExists(atPath: file.path) else { continue }
            let parsed = try parse(String(contentsOf: file, encoding: .utf8))
            configuration = configuration.merging(parsed)
        }
        return configuration
    }

    public static func parse(_ text: String) throws -> MwmConfiguration {
        let text = preprocessIncludes(text)
        var menus: [String: MwmMenu] = [:]
        var keys: [MwmKeyBinding] = []
        var buttons: [MwmButtonBinding] = []
        let lines = text.split(whereSeparator: \.isNewline).map {
            String($0).trimmingCharacters(in: .whitespaces)
        }
        var index = 0
        while index < lines.count {
            let line = stripComment(lines[index])
            guard !line.isEmpty else { index += 1; continue }
            let tokens = tokenize(line)
            guard let section = tokens.first?.lowercased() else { index += 1; continue }
            if ["menu", "keys", "buttons"].contains(section), tokens.count >= 2 {
                let name = tokens[1]
                index += 1
                var body: [[String]] = []
                var depth = tokens.dropFirst(2).contains("{") ? 1 : 0
                while index < lines.count {
                    let bodyLine = stripComment(lines[index])
                    let bodyTokens = tokenize(bodyLine)
                    if depth == 0, bodyTokens.contains("{") {
                        depth = 1
                        index += 1
                        continue
                    }
                    depth += bodyTokens.filter { $0 == "{" }.count
                    depth -= bodyTokens.filter { $0 == "}" }.count
                    if bodyTokens != ["{"] && bodyTokens != ["}"] && !bodyTokens.isEmpty {
                        body.append(bodyTokens.filter { $0 != "{" && $0 != "}" })
                    }
                    index += 1
                    if depth <= 0 { break }
                }
                switch section {
                case "menu":
                    menus[name] = MwmMenu(name: name, items: parseMenuItems(body))
                case "keys":
                    keys.append(contentsOf: parseKeys(body))
                case "buttons":
                    buttons.append(contentsOf: parseButtons(body))
                default:
                    break
                }
            } else {
                index += 1
            }
        }
        return MwmConfiguration(menus: menus, keyBindings: keys, buttonBindings: buttons)
    }

    private func merging(_ other: MwmConfiguration) -> MwmConfiguration {
        var resultMenus = menus
        for (name, menu) in other.menus { resultMenus[name] = menu }
        return MwmConfiguration(
            menus: resultMenus,
            keyBindings: other.keyBindings.isEmpty ? keyBindings : other.keyBindings,
            buttonBindings: other.buttonBindings.isEmpty ? buttonBindings : other.buttonBindings
        )
    }

    private static func parseMenuItems(_ lines: [[String]]) -> [MwmMenuItem] {
        lines.compactMap { tokens in
            guard let functionIndex = tokens.firstIndex(where: { $0.lowercased().hasPrefix("f.") }) else {
                return nil
            }
            let preamble = Array(tokens[..<functionIndex])
            let actionTokens = Array(tokens[functionIndex...])
            let action = parseAction(actionTokens)
            let label = preamble.first ?? ""
            return MwmMenuItem(
                label: label == "no-label" ? "" : label,
                mnemonic: preamble.count >= 2 ? preamble[1].replacingOccurrences(of: "_", with: "") : nil,
                accelerator: preamble.lastIndex(where: { $0.contains("<Key>") }).map { preamble[$0] },
                action: action
            )
        }
    }

    private static func parseKeys(_ lines: [[String]]) -> [MwmKeyBinding] {
        lines.compactMap { tokens in
            guard tokens.count >= 3,
                  let actionIndex = tokens.firstIndex(where: { $0.lowercased().hasPrefix("f.") }),
                  let key = parseKeyChord(tokens[0]) else { return nil }
            return MwmKeyBinding(
                key: key.name,
                modifiers: key.modifiers,
                contexts: parseContexts(tokens[1]),
                action: parseAction(Array(tokens[actionIndex...]))
            )
        }
    }

    private static func parseButtons(_ lines: [[String]]) -> [MwmButtonBinding] {
        lines.compactMap { tokens in
            guard tokens.count >= 3,
                  let actionIndex = tokens.firstIndex(where: { $0.lowercased().hasPrefix("f.") }),
                  let chord = parseButtonChord(tokens[0]) else { return nil }
            return MwmButtonBinding(
                button: chord.button,
                modifiers: chord.modifiers,
                contexts: parseContexts(tokens[1]),
                onRelease: chord.onRelease,
                action: parseAction(Array(tokens[actionIndex...]))
            )
        }
    }

    public static func parseAction(_ tokens: [String]) -> MwmAction {
        guard let name = tokens.first?.lowercased() else { return .unknown("", nil) }
        let argument = tokens.count > 1 ? tokens.dropFirst().joined(separator: " ") : nil
        switch name {
        case "f.beep": return .beep
        case "f.circle_down": return .circleDown
        case "f.circle_up": return .circleUp
        case "f.exec": return .exec(argument ?? "")
        case "f.focus_color": return .focusColor
        case "f.focus_key": return .focusKey
        case "f.goto_workspace": return .goToWorkspace(argument ?? "")
        case "f.kill": return .kill
        case "f.lower": return .lower
        case "f.maximize": return .maximize
        case "f.menu": return .menu(argument ?? "")
        case "f.minimize": return .minimize
        case "f.move": return .move
        case "f.next_cmap": return .nextColormap
        case "f.next_key": return .nextKey(argument?.lowercased().contains("transient") == true)
        case "f.next_workspace": return .nextWorkspace
        case "f.nop": return .unknown(name, argument)
        case "f.normalize": return .normalize
        case "f.normalize_and_raise": return .normalizeAndRaise
        case "f.post_wmenu": return .postWindowMenu
        case "f.prev_cmap": return .previousColormap
        case "f.prev_key": return .previousKey(argument?.lowercased().contains("transient") == true)
        case "f.prev_workspace": return .previousWorkspace
        case "f.quit_mwm": return .quit
        case "f.raise": return .raise
        case "f.raise_lower": return .raiseLower
        case "f.refresh": return .refresh
        case "f.refresh_win": return .refreshWindow
        case "f.resize": return .resize
        case "f.restart": return .restart
        case "f.restore": return .restore
        case "f.restore_and_raise": return .restoreAndRaise
        case "f.separator": return .separator
        case "f.title": return .title
        default: return .unknown(name, argument)
        }
    }

    private static func parseContexts(_ text: String) -> MwmContext {
        var result: MwmContext = []
        for name in text.lowercased().split(separator: "|") {
            switch name {
            case "root": result.insert(.root)
            case "icon": result.insert(.icon)
            case "window": result.insert([.window, .frame, .client])
            case "frame": result.insert(.frame)
            case "title": result.insert(.title)
            case "app", "client": result.insert(.client)
            default: break
            }
        }
        return result
    }

    private static func parseKeyChord(_ text: String) -> (name: String, modifiers: UInt32)? {
        let marker = "<Key>"
        guard let range = text.range(of: marker, options: .caseInsensitive),
              !text[range.upperBound...].isEmpty else { return nil }
        return (String(text[range.upperBound...]), parseModifiers(String(text[..<range.lowerBound])))
    }

    private static func parseButtonChord(_ text: String) -> (button: Int, modifiers: UInt32, onRelease: Bool)? {
        let lower = text.lowercased()
        guard let buttonRange = lower.range(of: #"<btn([1-5])"#, options: .regularExpression) else {
            return nil
        }
        guard let buttonCharacter = lower[buttonRange].dropFirst(4).first,
              let button = Int(String(buttonCharacter)) else { return nil }
        let modifierText = String(text[..<buttonRange.lowerBound])
        return (button, parseModifiers(modifierText), lower.contains("up"))
    }

    private static func parseModifiers(_ text: String) -> UInt32 {
        var modifiers: UInt32 = 0
        let lower = text.lowercased()
        if lower.contains("shift") { modifiers |= 1 }
        if lower.contains("ctrl") || lower.contains("control") { modifiers |= 1 << 2 }
        if lower.contains("alt") || lower.contains("mod1") || lower.contains("meta") { modifiers |= 1 << 3 }
        if lower.contains("mod4") || lower.contains("super") { modifiers |= 1 << 6 }
        return modifiers
    }

    private static func stripComment(_ line: String) -> String {
        var quoted = false
        var escaped = false
        for (index, character) in line.enumerated() {
            if escaped { escaped = false; continue }
            if character == "\\" { escaped = true; continue }
            if character == "\"" { quoted.toggle(); continue }
            if character == "!" && !quoted {
                return String(line.prefix(index)).trimmingCharacters(in: .whitespaces)
            }
        }
        return line
    }

    private static func tokenize(_ line: String) -> [String] {
        var tokens: [String] = []
        var token = ""
        var quoted = false
        var escaped = false
        func flush() {
            if !token.isEmpty {
                tokens.append(token)
                token.removeAll(keepingCapacity: true)
            }
        }
        for character in line {
            if escaped {
                token.append(character)
                escaped = false
            } else if character == "\\" {
                escaped = true
            } else if character == "\"" {
                if quoted { flush() }
                quoted.toggle()
            } else if character == "{" || character == "}" {
                flush()
                tokens.append(String(character))
            } else if character.isWhitespace && !quoted {
                flush()
            } else {
                token.append(character)
            }
        }
        flush()
        return tokens
    }

    private static func preprocessIncludes(_ text: String) -> String {
        text.split(whereSeparator: \.isNewline).map(String.init).map { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("include") else { return line }
            let path = trimmed.dropFirst("include".count)
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            guard !path.isEmpty,
                  let included = try? String(
                    contentsOf: URL(fileURLWithPath: path),
                    encoding: .utf8
                  ) else {
                return line
            }
            return preprocessIncludes(included)
        }.joined(separator: "\n")
    }
}
