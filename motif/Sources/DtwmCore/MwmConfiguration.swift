import Foundation

public enum MwmConfigurationError: Error, LocalizedError {
    case includeNotFound(String)
    case includeCycle(String)
    case includeDepthExceeded(String)
    case invalidInclude(String)
    case unterminatedBlock(Int)

    public var errorDescription: String? {
        switch self {
        case .includeNotFound(let path): return "cannot read .mwmrc include: \(path)"
        case .includeCycle(let path): return "cyclic .mwmrc include: \(path)"
        case .includeDepthExceeded(let path): return ".mwmrc include nesting is too deep at: \(path)"
        case .invalidInclude(let detail): return "invalid .mwmrc include: \(detail)"
        case .unterminatedBlock(let line): return "line \(line): unterminated .mwmrc block"
        }
    }
}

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
    public static let system = Self(rawValue: 1 << 7)
    public static let minimize = Self(rawValue: 1 << 8)
    public static let maximize = Self(rawValue: 1 << 9)
    public static let resize = Self(rawValue: 1 << 10)
}

public enum MwmAction: Hashable, Sendable {
    case beep
    case circleDown
    case circleUp
    case exec(String)
    case focusColor
    case focusKey
    case goToWorkspace(String)
    case createWorkspace(String)
    case deleteWorkspace(String)
    case changeWorkspaceTitle(String)
    case workspacePresence
    case rename
    case version
    case occupyAllWorkspaces
    case removeFromWorkspace
    case kill
    case lower
    case maximize
    case menu(String)
    case minimize
    case move
    case nextColormap
    case nextKey(Bool)
    case nextWorkspace
    case nop
    case exitSession
    case lockDisplay
    case normalize
    case normalizeAndRaise
    case postWindowMenu
    case postRootMenu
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
    case packIcons
    case passKeys
    case screen(String)
    case sendMessage(UInt32)
    case setBehavior
    case invokeCommand(String)
    case desktopAction(String)
    case toggleFrontPanel
    case cci(modifier: String, entries: [String])
}

public struct MwmKeyBinding: Hashable, Sendable {
    public let key: String
    public let modifiers: UInt32
    public let contexts: MwmContext
    public let action: MwmAction
}

public enum MwmButtonEvent: Hashable, Sendable {
    case press
    case release
    case click
    case doubleClick
}

public struct MwmButtonBinding: Hashable, Sendable {
    public let button: Int
    public let modifiers: UInt32
    public let contexts: MwmContext
    public let kind: MwmButtonEvent
    public let action: MwmAction

    public var onRelease: Bool { kind == .release || kind == .click }

    public init(
        button: Int,
        modifiers: UInt32,
        contexts: MwmContext,
        kind: MwmButtonEvent = .press,
        action: MwmAction
    ) {
        self.button = button
        self.modifiers = modifiers
        self.contexts = contexts
        self.kind = kind
        self.action = action
    }

    public init(
        button: Int,
        modifiers: UInt32,
        contexts: MwmContext,
        onRelease: Bool,
        action: MwmAction
    ) {
        self.init(
            button: button,
            modifiers: modifiers,
            contexts: contexts,
            kind: onRelease ? .release : .press,
            action: action
        )
    }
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
    public static let defaultKeyBindingsName = "DefaultKeyBindings"
    public static let defaultButtonBindingsName = "DefaultButtonBindings"

    public let menus: [String: MwmMenu]
    /// Active key bindings (see `selecting`).
    public let keyBindings: [MwmKeyBinding]
    /// Active button bindings (see `selecting`).
    public let buttonBindings: [MwmButtonBinding]
    public let keyBindingSets: [String: [MwmKeyBinding]]
    public let buttonBindingSets: [String: [MwmButtonBinding]]
    /// Lines that were rejected while parsing, as "line N: reason".
    public let diagnostics: [String]

    public init(
        menus: [String: MwmMenu],
        keyBindings: [MwmKeyBinding],
        buttonBindings: [MwmButtonBinding],
        keyBindingSets: [String: [MwmKeyBinding]]? = nil,
        buttonBindingSets: [String: [MwmButtonBinding]]? = nil,
        diagnostics: [String] = []
    ) {
        self.menus = menus
        self.keyBindings = keyBindings
        self.buttonBindings = buttonBindings
        self.keyBindingSets = keyBindingSets ?? [Self.defaultKeyBindingsName: keyBindings]
        self.buttonBindingSets = buttonBindingSets ?? [Self.defaultButtonBindingsName: buttonBindings]
        self.diagnostics = diagnostics
    }

    private static let builtinText = """
    Menu DefaultRootMenu
    {
        "Root Menu" f.title
        "New Window" f.exec "xterm &"
        "About dtwm..." f.version
        "Shuffle Up" f.circle_up
        "Shuffle Down" f.circle_down
        "Refresh" f.refresh
        no-label f.separator
        "Restart" f.restart
        "Quit" f.quit_mwm
    }
    Menu DefaultWindowMenu
    {
        Restore _R Alt<Key>F5 f.restore
        Move _M Alt<Key>F7 f.move
        Size _S Alt<Key>F8 f.resize
        Minimize _n Alt<Key>F9 f.minimize
        Maximize _x Alt<Key>F10 f.maximize
        Lower _L Alt<Key>F3 f.lower
        no-label f.separator
        "Rename..." _a f.rename
        "Occupy Workspace..." _O f.workspace_presence
        "Occupy All Workspaces" _A f.occupy_all
        "Unoccupy Workspace" _U f.remove
        no-label f.separator
        Close _C Alt<Key>F4 f.kill
    }
    Keys DefaultKeyBindings
    {
        Alt<Key>Tab root|icon|window f.next_key
        Alt Shift<Key>Tab root|icon|window f.prev_key
        Alt<Key>F11 window f.prev_cmap
        Alt<Key>F12 window f.next_cmap
    }
    Buttons DefaultButtonBindings
    {
        <Btn1Down> frame f.raise
        <Btn3Down> root f.menu DefaultRootMenu
        <Btn3Down> frame f.post_wmenu
    }
    """

    public static var builtin: MwmConfiguration {
        (try? parse(builtinText)) ?? MwmConfiguration(menus: [:], keyBindings: [], buttonBindings: [])
    }

    public static func load(userFile: URL? = nil, systemFile: URL? = nil) throws -> MwmConfiguration {
        var configuration = builtin
        for file in [systemFile, userFile].compactMap({ $0 }) {
            guard FileManager.default.fileExists(atPath: file.path) else { continue }
            let parsed = try parse(
                String(contentsOf: file, encoding: .utf8),
                baseDirectory: file.deletingLastPathComponent(),
                sourceURL: file
            )
            configuration = configuration.merging(parsed)
        }
        return configuration
    }

    /// Returns the configuration with the named binding sets active. The accelerators of
    /// `windowMenu` are added as window/icon key bindings unless a binding already uses the key.
    public func selecting(
        keyBindings keyName: String = MwmConfiguration.defaultKeyBindingsName,
        buttonBindings buttonName: String = MwmConfiguration.defaultButtonBindingsName,
        windowMenu: String? = nil
    ) -> MwmConfiguration {
        var keys = keyBindingSets[keyName]
            ?? keyBindingSets[Self.defaultKeyBindingsName] ?? []
        var pendingMenus = windowMenu.map { [$0] } ?? []
        var visitedMenus: Set<String> = []
        while let menuName = pendingMenus.popLast() {
            guard visitedMenus.insert(menuName).inserted, let menu = menus[menuName] else { continue }
            for item in menu.items {
                if case .menu(let submenu) = item.action {
                    pendingMenus.append(submenu)
                }
                guard let accelerator = item.accelerator,
                      let chord = Self.parseKeyChord(accelerator) else { continue }
                let conflicting = keys.filter {
                    $0.key == chord.name && $0.modifiers == chord.modifiers
                }
                var contexts: MwmContext = [.window, .icon]
                if conflicting.contains(where: {
                    !$0.contexts.intersection([.window, .frame, .title, .client, .system,
                                               .minimize, .maximize, .resize]).isEmpty
                }) {
                    contexts.remove(.window)
                }
                if conflicting.contains(where: { $0.contexts.contains(.icon) }) {
                    contexts.remove(.icon)
                }
                if !contexts.isEmpty {
                    keys.append(MwmKeyBinding(
                        key: chord.name,
                        modifiers: chord.modifiers,
                        contexts: contexts,
                        action: item.action
                    ))
                }
            }
        }
        let buttons = buttonBindingSets[buttonName]
            ?? buttonBindingSets[Self.defaultButtonBindingsName] ?? []
        return MwmConfiguration(
            menus: menus,
            keyBindings: keys,
            buttonBindings: buttons,
            keyBindingSets: keyBindingSets,
            buttonBindingSets: buttonBindingSets,
            diagnostics: diagnostics
        )
    }

    private func merging(_ other: MwmConfiguration) -> MwmConfiguration {
        let mergedMenus = menus.merging(other.menus) { _, new in new }
        let mergedKeys = keyBindingSets.merging(other.keyBindingSets) { _, new in new }
        let mergedButtons = buttonBindingSets.merging(other.buttonBindingSets) { _, new in new }
        return MwmConfiguration(
            menus: mergedMenus,
            keyBindings: mergedKeys[Self.defaultKeyBindingsName] ?? [],
            buttonBindings: mergedButtons[Self.defaultButtonBindingsName] ?? [],
            keyBindingSets: mergedKeys,
            buttonBindingSets: mergedButtons,
            diagnostics: diagnostics + other.diagnostics
        )
    }

    // MARK: - Parsing

    private struct Token {
        let text: String
        let quoted: Bool
        let start: String.Index
    }

    private struct Line {
        let number: Int
        let text: String
    }

    public static func parse(
        _ text: String,
        baseDirectory: URL? = nil,
        sourceURL: URL? = nil
    ) throws -> MwmConfiguration {
        let initialStack = sourceURL.map { Set([$0.standardizedFileURL]) } ?? []
        let expanded = try expandIncludes(
            text,
            baseDirectory: baseDirectory,
            includeStack: initialStack,
            depth: 0
        )
        let lines = logicalLines(expanded)
        var menus: [String: MwmMenu] = [:]
        var keySets: [String: [MwmKeyBinding]] = [:]
        var buttonSets: [String: [MwmButtonBinding]] = [:]
        var diagnostics: [String] = []

        var index = 0
        while index < lines.count {
            let header = lines[index]
            index += 1
            var headerTokens = tokenize(header.text)
            guard let keyword = headerTokens.first?.text.lowercased() else { continue }
            var opened = false
            if headerTokens.last?.text == "{", !headerTokens.last!.quoted {
                opened = true
                headerTokens.removeLast()
            }
            if !opened, index < lines.count, lines[index].text == "{" {
                opened = true
                index += 1
            }
            guard opened else {
                diagnostics.append("line \(header.number): expected '{' after \(keyword)")
                continue
            }
            var body: [Line] = []
            var depth = 1
            var closed = false
            while index < lines.count {
                let line = lines[index]
                index += 1
                if line.text == "}" {
                    depth -= 1
                    if depth == 0 {
                        closed = true
                        break
                    }
                } else if line.text.hasSuffix("{") {
                    depth += 1
                }
                body.append(line)
            }
            guard closed else { throw MwmConfigurationError.unterminatedBlock(header.number) }
            let name = headerTokens.count >= 2 ? headerTokens[1].text : ""
            switch keyword {
            case "menu" where !name.isEmpty:
                menus[name] = MwmMenu(
                    name: name,
                    items: body.compactMap { parseMenuItem($0, diagnostics: &diagnostics) }
                )
            case "keys" where !name.isEmpty:
                keySets[name] = body.compactMap { parseKeyBinding($0, diagnostics: &diagnostics) }
            case "buttons" where !name.isEmpty:
                buttonSets[name] = body.compactMap { parseButtonBinding($0, diagnostics: &diagnostics) }
            default:
                // CDE blocks (Controls, Set, ...) are handled by the dtwm layer.
                break
            }
        }
        return MwmConfiguration(
            menus: menus,
            keyBindings: keySets[defaultKeyBindingsName] ?? [],
            buttonBindings: buttonSets[defaultButtonBindingsName] ?? [],
            keyBindingSets: keySets,
            buttonBindingSets: buttonSets,
            diagnostics: diagnostics
        )
    }

    private static func isFunctionToken(_ token: Token) -> Bool {
        guard !token.quoted else { return false }
        return token.text.lowercased().hasPrefix("f.") || token.text.hasPrefix("!")
    }

    private static func parseFunction(
        _ tokens: [Token],
        at index: Int,
        in line: String
    ) -> MwmAction {
        var name = tokens[index].text.lowercased()
        let rest = Array(tokens[(index + 1)...])
        var argumentStart: String.Index?
        var inline: String?
        if name.hasPrefix("!") {
            inline = String(tokens[index].text.dropFirst())
            name = "f.exec"
            argumentStart = rest.first?.start
        } else {
            argumentStart = rest.first?.start
        }
        var argument: String?
        if name == "f.action" {
            if let start = argumentStart {
                argument = String(line[start...]).trimmingCharacters(in: .whitespaces)
            }
        } else if name == "f.exec" {
            if let inline, !inline.isEmpty {
                let tail = argumentStart.map { String(line[$0...]).trimmingCharacters(in: .whitespaces) }
                argument = [inline, tail].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
            } else if rest.count == 1, rest[0].quoted {
                argument = rest[0].text
            } else if let start = argumentStart {
                argument = String(line[start...]).trimmingCharacters(in: .whitespaces)
            }
        } else if !rest.isEmpty {
            argument = rest.map(\.text).joined(separator: " ")
        }
        return action(name: name, argument: argument)
    }

    private static func parseMenuItem(_ line: Line, diagnostics: inout [String]) -> MwmMenuItem? {
        let tokens = tokenize(line.text)
        if let first = tokens.first, !first.quoted,
           ["<", "->", "=", "~"].contains(where: { first.text.hasPrefix($0) }) {
            var specification = line.text.trimmingCharacters(in: .whitespaces)
            let modifier: String
            if specification.hasPrefix("=>") {
                modifier = "delimit_cascade"
                specification.removeFirst(2)
            } else if specification.hasPrefix("->") {
                modifier = "cascade"
                specification.removeFirst(2)
            } else if specification.hasPrefix("=") {
                modifier = "delimit"
                specification.removeFirst()
            } else if specification.hasPrefix("~") {
                modifier = "exclude"
                specification.removeFirst()
            } else {
                modifier = "none"
            }
            guard let action = parseCCI("\(modifier) \(specification)") else {
                diagnostics.append("line \(line.number): invalid client command specification")
                return nil
            }
            return MwmMenuItem(label: "DEFAULT_NAME", mnemonic: nil, accelerator: nil, action: action)
        }
        guard let functionIndex = tokens.firstIndex(where: isFunctionToken) else {
            diagnostics.append("line \(line.number): menu item has no function")
            return nil
        }
        var label = ""
        var mnemonic: String?
        var acceleratorParts: [String] = []
        for (offset, token) in tokens[..<functionIndex].enumerated() {
            if offset == 0 {
                label = token.text == "no-label" && !token.quoted ? "" : token.text
            } else if !token.quoted, token.text.hasPrefix("_"), token.text.count == 2 {
                mnemonic = String(token.text.dropFirst())
            } else {
                acceleratorParts.append(token.text)
            }
        }
        let accelerator = acceleratorParts.joined(separator: " ")
        if !accelerator.isEmpty, parseKeyChord(accelerator) == nil {
            diagnostics.append("line \(line.number): invalid menu accelerator '\(accelerator)'")
        }
        let action = parseFunction(tokens, at: functionIndex, in: line.text)
        if case .unknown(let name, _) = action {
            diagnostics.append("line \(line.number): invalid or unsupported function '\(name)'")
        }
        return MwmMenuItem(
            label: label,
            mnemonic: mnemonic,
            accelerator: parseKeyChord(accelerator) == nil ? nil : accelerator,
            action: action
        )
    }

    /// Splits "mods<Event>detail contexts function" into the chord, contexts and function index.
    private static func splitBinding(
        _ line: Line,
        diagnostics: inout [String]
    ) -> (tokens: [Token], chord: String, contexts: MwmContext, function: Int)? {
        let tokens = tokenize(line.text)
        guard let chordIndex = tokens.firstIndex(where: { $0.text.contains("<") }),
              let functionIndex = tokens.firstIndex(where: isFunctionToken),
              functionIndex > chordIndex else {
            diagnostics.append("line \(line.number): malformed binding")
            return nil
        }
        let chord = tokens[...chordIndex].map(\.text).joined(separator: " ")
        let contextText = tokens[(chordIndex + 1)..<functionIndex].map(\.text).joined()
        guard let contexts = parseContexts(contextText) else {
            diagnostics.append("line \(line.number): unknown context '\(contextText)'")
            return nil
        }
        return (tokens, chord, contexts, functionIndex)
    }

    private static func parseKeyBinding(_ line: Line, diagnostics: inout [String]) -> MwmKeyBinding? {
        guard let parts = splitBinding(line, diagnostics: &diagnostics) else { return nil }
        guard let key = parseKeyChord(parts.chord) else {
            diagnostics.append("line \(line.number): invalid key specification '\(parts.chord)'")
            return nil
        }
        let action = parseFunction(parts.tokens, at: parts.function, in: line.text)
        if case .unknown(let name, _) = action {
            diagnostics.append("line \(line.number): invalid or unsupported function '\(name)'")
        }
        return MwmKeyBinding(
            key: key.name,
            modifiers: key.modifiers,
            contexts: parts.contexts,
            action: action
        )
    }

    private static func parseButtonBinding(
        _ line: Line,
        diagnostics: inout [String]
    ) -> MwmButtonBinding? {
        guard let parts = splitBinding(line, diagnostics: &diagnostics) else { return nil }
        guard let chord = parseButtonChord(parts.chord) else {
            diagnostics.append("line \(line.number): invalid button specification '\(parts.chord)'")
            return nil
        }
        let action = parseFunction(parts.tokens, at: parts.function, in: line.text)
        if case .unknown(let name, _) = action {
            diagnostics.append("line \(line.number): invalid or unsupported function '\(name)'")
        }
        return MwmButtonBinding(
            button: chord.button,
            modifiers: chord.modifiers,
            contexts: parts.contexts,
            kind: chord.kind,
            action: action
        )
    }

    public static func parseAction(_ tokens: [String]) -> MwmAction {
        guard let name = tokens.first?.lowercased() else { return .unknown("", nil) }
        let argument = tokens.count > 1 ? tokens.dropFirst().joined(separator: " ") : nil
        return action(name: name, argument: argument)
    }

    private static func action(name: String, argument: String?) -> MwmAction {
        let flags = argument?.lowercased() ?? ""
        switch name {
        case "f.beep": return .beep
        case "f.circle_down": return .circleDown
        case "f.circle_up": return .circleUp
        case "f.cci": return parseCCI(argument) ?? .unknown(name, argument)
        case "f.exec": return .exec(argument ?? "")
        case "f.action": return .desktopAction(argument ?? "")
        case "f.focus_color": return .focusColor
        case "f.focus_key": return .focusKey
        case "f.toggle_frontpanel": return .toggleFrontPanel
        case "f.rename": return .rename
        case "f.version": return .version
        case "f.workspace_presence": return .workspacePresence
        case "f.goto_workspace": return .goToWorkspace(argument ?? "")
        case "f.create_workspace": return .createWorkspace(argument ?? "")
        case "f.delete_workspace": return .deleteWorkspace(argument ?? "")
        case "f.change_workspace_title": return .changeWorkspaceTitle(argument ?? "")
        case "f.kill": return .kill
        case "f.lower": return .lower
        case "f.maximize": return .maximize
        case "f.menu": return .menu(argument ?? "")
        case "f.minimize": return .minimize
        case "f.move": return .move
        case "f.next_cmap": return .nextColormap
        case "f.next_key": return .nextKey(flags.contains("transient"))
        case "f.next_workspace": return .nextWorkspace
        case "f.exit_session": return .exitSession
        case "f.lock_display": return .lockDisplay
        case "f.nop": return .nop
        case "f.occupy_all": return .occupyAllWorkspaces
        case "f.normalize": return .normalize
        case "f.normalize_and_raise": return .normalizeAndRaise
        case "f.post_wmenu": return .postWindowMenu
        case "f.post_rmenu": return .postRootMenu
        case "f.pack_icons": return .packIcons
        case "f.pass_keys": return .passKeys
        case "f.screen": return .screen(argument ?? "")
        case "f.send_msg":
            guard let argument, let number = parseNumber(argument) else { return .unknown(name, argument) }
            return .sendMessage(number)
        case "f.set_behavior": return .setBehavior
        case "f.invoke_command": return .invokeCommand(argument ?? "")
        case "f.prev_cmap": return .previousColormap
        case "f.prev_key": return .previousKey(flags.contains("transient"))
        case "f.prev_workspace": return .previousWorkspace
        case "f.quit_mwm": return .quit
        case "f.raise": return .raise
        case "f.raise_lower": return .raiseLower
        case "f.refresh": return .refresh
        case "f.refresh_win": return .refreshWindow
        case "f.resize": return .resize
        case "f.restart": return .restart
        case "f.remove": return .removeFromWorkspace
        case "f.restore": return .restore
        case "f.restore_and_raise": return .restoreAndRaise
        case "f.separator": return .separator
        case "f.title": return .title
        default: return .unknown(name, argument)
        }
    }

    private static func parseNumber(_ text: String) -> UInt32? {
        let value = text.trimmingCharacters(in: .whitespaces)
        if value.hasPrefix("0x") || value.hasPrefix("0X") {
            return UInt32(value.dropFirst(2), radix: 16)
        }
        if value.count > 1, value.hasPrefix("0") {
            return UInt32(value.dropFirst(), radix: 8)
        }
        return UInt32(value, radix: 10)
    }

    private static func parseCCI(_ argument: String?) -> MwmAction? {
        guard let argument else { return nil }
        let parts = argument.split(maxSplits: 1, whereSeparator: { $0.isWhitespace }).map(String.init)
        guard let first = parts.first else { return nil }
        let modifiers: Set<String> = [
            "none", "inline", "cascade", "delimit", "delimit_inline",
            "delimit_cascade", "exclude",
        ]
        let modifier: String
        let entriesText: String
        if first.hasPrefix("<") {
            modifier = "none"
            entriesText = argument.replacingOccurrences(
                of: "\\s*\\.\\s*",
                with: ".",
                options: .regularExpression
            )
        } else {
            guard modifiers.contains(first.lowercased()), parts.count == 2 else { return nil }
            modifier = first.lowercased()
            entriesText = parts[1].replacingOccurrences(
                of: "\\s*\\.\\s*",
                with: ".",
                options: .regularExpression
            )
        }
        let entries = entriesText.split(separator: ".", omittingEmptySubsequences: false).map {
            String($0).trimmingCharacters(in: .whitespaces)
        }
        guard !entries.isEmpty, entries.allSatisfy({ entry in
            guard entry.first == "<", entry.last == ">", entry.count > 2 else { return false }
            let name = entry.dropFirst().dropLast().trimmingCharacters(in: .whitespaces)
            return !name.isEmpty && (name == "*" || name.allSatisfy {
                $0.isLetter || $0.isNumber || $0 == "_" || $0 == " " || $0 == "\t"
            })
        }) else { return nil }
        return .cci(modifier: modifier, entries: entries)
    }

    private static func parseContexts(_ text: String) -> MwmContext? {
        var result: MwmContext = []
        let frameParts: MwmContext = [.frame, .title, .system, .minimize, .maximize, .resize]
        let names = text.lowercased().split(separator: "|", omittingEmptySubsequences: false)
        guard !names.isEmpty, names.allSatisfy({ !$0.isEmpty }) else { return nil }
        for name in names {
            switch name {
            case "root": result.insert(.root)
            case "icon": result.insert(.icon)
            case "window": result.formUnion(frameParts.union([.window, .client]))
            // In the C parser, `frame` is a distinct subcontext of a managed
            // window. Include it alongside the title and frame controls so a
            // binding applies to clicks on the frame itself as well.
            case "frame": result.formUnion(frameParts)
            case "title": result.insert(.title)
            case "app": result.insert(.client)
            case "border": result.insert(.resize)
            default: return nil
            }
        }
        return result.isEmpty ? nil : result
    }

    private static let modifierMasks: [String: UInt32] = [
        "none": 0, "shift": 1, "lock": 1 << 1, "ctrl": 1 << 2, "alt": 1 << 3,
        "meta": 1 << 3, "mod1": 1 << 3, "mod2": 1 << 4, "mod3": 1 << 5,
        "mod4": 1 << 6, "mod5": 1 << 7,
    ]

    private static func parseModifiers(_ text: String) -> UInt32? {
        var modifiers: UInt32 = 0
        for name in text.lowercased().split(whereSeparator: { $0.isWhitespace }) {
            guard let mask = modifierMasks[String(name)] else { return nil }
            modifiers |= mask
        }
        return modifiers
    }

    public static func parseKeyChord(_ text: String) -> (name: String, modifiers: UInt32)? {
        guard let range = text.range(of: "<Key>", options: .caseInsensitive),
              !text[range.upperBound...].isEmpty,
              let modifiers = parseModifiers(String(text[..<range.lowerBound])) else { return nil }
        let name = String(text[range.upperBound...]).trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, !name.contains(where: { $0.isWhitespace }) else { return nil }
        return (name, modifiers)
    }

    private static func parseButtonChord(
        _ text: String
    ) -> (button: Int, modifiers: UInt32, kind: MwmButtonEvent)? {
        guard let open = text.firstIndex(of: "<"), let close = text.firstIndex(of: ">"),
              open < close,
              text[text.index(after: close)...].allSatisfy({ $0.isWhitespace }),
              let modifiers = parseModifiers(String(text[..<open])) else { return nil }
        let event = text[text.index(after: open)..<close].lowercased()
        guard event.hasPrefix("btn"), let button = Int(String(event.dropFirst(3).prefix(1))),
              (1...5).contains(button) else { return nil }
        let kind: MwmButtonEvent
        switch event.dropFirst(4) {
        case "down": kind = .press
        case "up": kind = .release
        case "click": kind = .click
        case "click2": kind = .doubleClick
        default: return nil
        }
        return (button, modifiers, kind)
    }

    /// Joins backslash continuations and drops blank and comment lines (`!` or `#` at line start).
    private static func logicalLines(_ text: String) -> [Line] {
        var result: [Line] = []
        var pending = ""
        var pendingNumber = 0
        for (offset, physical) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            var line = String(physical).replacingOccurrences(of: "\r", with: "")
            if pending.isEmpty { pendingNumber = offset + 1 }
            line = removingInlineComment(from: line)
            let continuation = line.trimmingCharacters(in: .whitespaces).hasSuffix("\\")
            if continuation {
                let lastNonWhitespace = line.lastIndex(where: { !$0.isWhitespace })!
                line.remove(at: lastNonWhitespace)
                pending += line
                continue
            }
            line = pending + line
            pending = ""
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("!") || trimmed.hasPrefix("#") { continue }
            result.append(Line(number: pendingNumber, text: trimmed))
        }
        let trailing = pending.trimmingCharacters(in: .whitespaces)
        if !trailing.isEmpty { result.append(Line(number: pendingNumber, text: trailing)) }
        return result
    }

    /// `#` comments are accepted as an extension without treating the `!command`
    /// execution form used by Motif menus as a comment.
    private static func removingInlineComment(from line: String) -> String {
        var quoted = false
        var escaped = false
        for index in line.indices {
            let character = line[index]
            if escaped {
                escaped = false
            } else if character == "\\" {
                escaped = true
            } else if character == "\"" {
                quoted.toggle()
            } else if !quoted && character == "#" {
                return String(line[..<index])
            }
        }
        return line
    }

    private static func tokenize(_ line: String) -> [Token] {
        var tokens: [Token] = []
        var text = ""
        var start: String.Index?
        var quoted = false
        var inQuotes = false
        var escaped = false
        func flush() {
            if let start {
                tokens.append(Token(text: text, quoted: quoted, start: start))
            }
            text = ""
            start = nil
            quoted = false
        }
        var index = line.startIndex
        while index < line.endIndex {
            let character = line[index]
            defer { index = line.index(after: index) }
            if escaped {
                text.append(character)
                escaped = false
            } else if character == "\\" {
                if start == nil { start = index }
                escaped = true
            } else if character == "\"" {
                if inQuotes {
                    inQuotes = false
                    flush()
                } else {
                    flush()
                    inQuotes = true
                    quoted = true
                    start = index
                }
            } else if character.isWhitespace && !inQuotes {
                flush()
            } else {
                if start == nil { start = index }
                text.append(character)
            }
        }
        flush()
        return tokens
    }

    private static func expandIncludes(
        _ text: String,
        baseDirectory: URL?,
        includeStack: Set<URL>,
        depth: Int
    ) throws -> String {
        var result: [String] = []
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var index = 0
        while index < lines.count {
            let line = lines[index]
            index += 1
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            let lower = trimmed.lowercased()
            guard lower == "include" || lower.hasPrefix("include ") || lower.hasPrefix("include\t") else {
                result.append(line)
                continue
            }

            var includePaths: [String] = []
            let inlinePath = trimmed.dropFirst("include".count)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !inlinePath.isEmpty {
                // Retain the one-file inline spelling accepted by earlier Swift
                // configurations, as well as CDE's canonical include { ... } form.
                if let pathToken = tokenize(inlinePath).first {
                    includePaths.append(pathToken.text)
                }
            } else {
                while index < lines.count && isConfigurationCommentOrBlank(lines[index]) { index += 1 }
                guard index < lines.count, lines[index].trimmingCharacters(in: .whitespaces) == "{" else {
                    throw MwmConfigurationError.invalidInclude("expected '{' after include")
                }
                index += 1
                var closed = false
                while index < lines.count {
                    let includeLine = lines[index]
                    index += 1
                    let entry = includeLine.trimmingCharacters(in: .whitespacesAndNewlines)
                    if entry == "}" {
                        closed = true
                        break
                    }
                    guard !isConfigurationCommentOrBlank(includeLine) else { continue }
                    guard let pathToken = tokenize(entry).first else { continue }
                    includePaths.append(pathToken.text)
                }
                guard closed else {
                    throw MwmConfigurationError.invalidInclude("unterminated include block")
                }
            }
            guard !includePaths.isEmpty else {
                throw MwmConfigurationError.invalidInclude("no files specified")
            }
            for pathToken in includePaths {
                let expandedPath = expandEnvironmentPath(pathToken)
                let unresolvedURL = URL(fileURLWithPath: expandedPath, relativeTo: baseDirectory)
                let url = unresolvedURL.standardizedFileURL
                guard !includeStack.contains(url) else {
                    throw MwmConfigurationError.includeCycle(url.path)
                }
                guard depth < 32 else {
                    throw MwmConfigurationError.includeDepthExceeded(url.path)
                }
                let included: String
                do {
                    included = try String(contentsOf: url, encoding: .utf8)
                } catch {
                    throw MwmConfigurationError.includeNotFound(url.path)
                }
                var nestedStack = includeStack
                nestedStack.insert(url)
                result.append(try expandIncludes(
                    included,
                    baseDirectory: url.deletingLastPathComponent(),
                    includeStack: nestedStack,
                    depth: depth + 1
                ))
            }
        }
        return result.joined(separator: "\n")
    }

    private static func isConfigurationCommentOrBlank(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty || trimmed.hasPrefix("!") || trimmed.hasPrefix("#")
    }

    /// Matches the legacy _DtWmParseFilenameExpand behavior: `$NAME` is
    /// expanded through the next `$`, `/`, or end of token; undefined names vanish.
    private static func expandEnvironmentPath(_ path: String) -> String {
        let tildeExpanded = path.hasPrefix("~")
            ? FileManager.default.homeDirectoryForCurrentUser.path + path.dropFirst()
            : path
        let characters = Array(tildeExpanded)
        var output = ""
        var index = 0
        while index < characters.count {
            guard characters[index] == "$" else {
                output.append(characters[index])
                index += 1
                continue
            }
            index += 1
            let start = index
            while index < characters.count, characters[index] != "$", characters[index] != "/" {
                index += 1
            }
            if start < index {
                output += ProcessInfo.processInfo.environment[String(characters[start..<index])] ?? ""
            } else {
                output.append("$")
            }
        }
        return output
    }
}
