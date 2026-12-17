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
    /// CDE WSM conditional key context. It qualifies a binding but is not a
    /// pointer/window context used by event dispatch.
    public static let ifkey = Self(rawValue: 1 << 11)
}

public enum MwmAction: Hashable, Sendable {
    case beep
    case circleDown(MwmWindowGroup)
    case circleUp(MwmWindowGroup)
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
    case lower(String?)
    case maximize
    case menu(String)
    case minimize
    case move
    case nextColormap
    case nextKey(MwmWindowGroup)
    case nextWorkspace
    case nop
    case exitSession
    case lockDisplay
    case normalize
    case normalizeAndRaise(String?)
    case postWindowMenu
    case postRootMenu
    case previousColormap
    case previousKey(MwmWindowGroup)
    case previousWorkspace
    case quit
    case raise(String?)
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

public struct MwmWindowGroup: OptionSet, Hashable, Sendable {
    public let rawValue: UInt32
    public init(rawValue: UInt32) { self.rawValue = rawValue }
    public static let window = Self(rawValue: 1 << 0)
    public static let icon = Self(rawValue: 1 << 1)
    public static let transient = Self(rawValue: 1 << 2)
    public static let `default`: Self = [.window, .icon]
    public static let all: Self = [.window, .icon, .transient]
}

public enum MwmImplementation: Sendable, Equatable {
    case mwm
    case dtwm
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
    public let sourceLocation: String?

    public init(
        label: String,
        mnemonic: String?,
        accelerator: String?,
        action: MwmAction,
        sourceLocation: String? = nil
    ) {
        self.label = label
        self.mnemonic = mnemonic
        self.accelerator = accelerator
        self.action = action
        self.sourceLocation = sourceLocation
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
    /// Recoverable parse diagnostics, qualified with their source file and line.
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

    public static func load(
        userFile: URL? = nil,
        systemFile: URL? = nil,
        implementation: MwmImplementation = .mwm
    ) throws -> MwmConfiguration {
        var configuration = builtin
        for file in [systemFile, userFile].compactMap({ $0 }) {
            guard FileManager.default.fileExists(atPath: file.path) else { continue }
            let parsed = try parse(
                String(contentsOf: file, encoding: .utf8),
                // Legacy ConfigStackPush opens relative include names from
                // the WM process working directory, not beside the including
                // file. Keep this explicit for nested include blocks too.
                baseDirectory: URL(fileURLWithPath: FileManager.default.currentDirectoryPath),
                sourceURL: file,
                deferReferenceValidation: true
            )
            configuration = configuration.merging(parsed)
        }
        var menus = configuration.menus
        var diagnostics = configuration.diagnostics
        validateMenuReferences(menus: &menus, diagnostics: &diagnostics)
        if implementation == .mwm {
            let dtwmOnly = Set([
                "f.action", "f.create_workspace", "f.delete_workspace", "f.goto_workspace",
                "f.help", "f.help_mode", "f.marquee_selection", "f.next_workspace",
                "f.occupy_all", "f.prev_workspace", "f.remove", "f.set_context",
                "f.workspace_presence", "f.zz_debug", "f.toggle_frontpanel", "f.version",
                "f.exit_session", "f.lock_display", "f.change_workspace_title", "f.rename",
            ])
            func filter(_ action: MwmAction, location: String) -> MwmAction {
                let name: String?
                switch action {
                case .desktopAction: name = "f.action"
                case .rename: name = "f.rename"
                case .createWorkspace: name = "f.create_workspace"
                case .deleteWorkspace: name = "f.delete_workspace"
                case .goToWorkspace: name = "f.goto_workspace"
                case .nextWorkspace: name = "f.next_workspace"
                case .previousWorkspace: name = "f.prev_workspace"
                case .occupyAllWorkspaces: name = "f.occupy_all"
                case .removeFromWorkspace: name = "f.remove"
                case .workspacePresence: name = "f.workspace_presence"
                case .toggleFrontPanel: name = "f.toggle_frontpanel"
                case .version: name = "f.version"
                case .exitSession: name = "f.exit_session"
                case .lockDisplay: name = "f.lock_display"
                case .changeWorkspaceTitle: name = "f.change_workspace_title"
                case let .unknown(rawName, _): name = rawName
                default: name = nil
                }
                guard let name, dtwmOnly.contains(name) else { return action }
                diagnostics.append("\(location): '\(name)' is a dtwm/WSM extension and is unavailable in mwm; using f.nop")
                return .nop
            }
            for (name, menu) in menus {
                menus[name] = MwmMenu(name: name, items: menu.items.map { item in
                    MwmMenuItem(
                        label: item.label, mnemonic: item.mnemonic, accelerator: item.accelerator,
                        action: filter(item.action, location: item.sourceLocation ?? "<configuration>"),
                        sourceLocation: item.sourceLocation
                    )
                })
            }
            func filterBinding(_ binding: MwmKeyBinding) -> MwmKeyBinding {
                MwmKeyBinding(key: binding.key, modifiers: binding.modifiers, contexts: binding.contexts,
                              action: filter(binding.action, location: "<configuration>"))
            }
            func filterBinding(_ binding: MwmButtonBinding) -> MwmButtonBinding {
                MwmButtonBinding(button: binding.button, modifiers: binding.modifiers, contexts: binding.contexts,
                                 kind: binding.kind, action: filter(binding.action, location: "<configuration>"))
            }
            configuration = MwmConfiguration(
                menus: menus,
                keyBindings: configuration.keyBindings.map(filterBinding),
                buttonBindings: configuration.buttonBindings.map(filterBinding),
                keyBindingSets: configuration.keyBindingSets.mapValues { $0.map(filterBinding) },
                buttonBindingSets: configuration.buttonBindingSets.mapValues { $0.map(filterBinding) },
                diagnostics: diagnostics
            )
            diagnostics = configuration.diagnostics
        }
        return MwmConfiguration(
            menus: menus,
            keyBindings: configuration.keyBindings,
            buttonBindings: configuration.buttonBindings,
            keyBindingSets: configuration.keyBindingSets,
            buttonBindingSets: configuration.buttonBindingSets,
            diagnostics: diagnostics
        )
    }

    /// Returns the configuration with the named binding sets active. The accelerators of
    /// `windowMenu` are added as window/icon key bindings unless a binding already uses the key.
    public func selecting(
        keyBindings keyName: String = MwmConfiguration.defaultKeyBindingsName,
        buttonBindings buttonName: String = MwmConfiguration.defaultButtonBindingsName,
        windowMenu: String? = nil
    ) -> MwmConfiguration {
        var keys = keyBindingSets[keyName] ?? []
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
        let buttons = buttonBindingSets[buttonName] ?? []
        var selectionDiagnostics = diagnostics
        if keyBindingSets[keyName] == nil {
            selectionDiagnostics.append("<resources>: key binding set '\(keyName)' was not defined")
        }
        if buttonBindingSets[buttonName] == nil {
            selectionDiagnostics.append("<resources>: button binding set '\(buttonName)' was not defined")
        }
        if let windowMenu, menus[windowMenu] == nil {
            selectionDiagnostics.append("<resources>: window menu '\(windowMenu)' was not defined")
        }
        return MwmConfiguration(
            menus: menus,
            keyBindings: keys,
            buttonBindings: buttons,
            keyBindingSets: keyBindingSets,
            buttonBindingSets: buttonBindingSets,
            diagnostics: selectionDiagnostics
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
        let source: String
        let number: Int
        let text: String
    }

    private struct PhysicalLine {
        let source: String
        let number: Int
        let text: String
    }

    private static func diagnostic(_ line: Line, _ message: String) -> String {
        "\(line.source):\(line.number): \(message)"
    }

    private static func hasUnterminatedQuote(_ text: String) -> Bool {
        var quoted = false
        var escaped = false
        for character in text {
            if escaped {
                escaped = false
            } else if character == "\\" {
                escaped = true
            } else if character == "\"" {
                quoted.toggle()
            }
        }
        return quoted
    }

    public static func parse(
        _ text: String,
        baseDirectory: URL? = nil,
        sourceURL: URL? = nil,
        deferReferenceValidation: Bool = false
    ) throws -> MwmConfiguration {
        let source = sourceURL?.standardizedFileURL.path ?? "<string>"
        let initialStack = sourceURL.map { Set([$0.standardizedFileURL]) } ?? []
        let physicalLines = text.components(separatedBy: .newlines).enumerated().map {
            PhysicalLine(source: source, number: $0.offset + 1, text: $0.element)
        }
        let expanded = expandIncludes(
            physicalLines,
            baseDirectory: baseDirectory,
            includeStack: initialStack,
            depth: 0
        )
        let lines = logicalLines(expanded.lines)
        var menus: [String: MwmMenu] = [:]
        var keySets: [String: [MwmKeyBinding]] = [:]
        var buttonSets: [String: [MwmButtonBinding]] = [:]
        var diagnostics = expanded.diagnostics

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
                diagnostics.append(diagnostic(header, "expected '{' after \(keyword)"))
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
            guard closed else {
                diagnostics.append(diagnostic(header, "unterminated \(keyword) block"))
                break
            }
            let name = headerTokens.count >= 2 ? headerTokens[1].text : ""
            if ["menu", "keys", "buttons"].contains(keyword), name.isEmpty {
                diagnostics.append(diagnostic(header, "\(keyword) block has no name; skipping contents"))
            }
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
        if !deferReferenceValidation {
            validateMenuReferences(menus: &menus, diagnostics: &diagnostics)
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
            let raw = String(line[tokens[index].start...])
            inline = String(raw.dropFirst()).trimmingCharacters(in: .whitespaces)
            name = "f.exec"
            argumentStart = nil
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
                argument = inline
            } else if rest.count == 1, rest[0].quoted {
                argument = rest[0].text
            } else if let start = argumentStart {
                argument = String(line[start...]).trimmingCharacters(in: .whitespaces)
            }
        } else if ["f.lower", "f.raise", "f.normalize_and_raise"].contains(name),
                  let start = argumentStart {
            argument = String(line[start...]).trimmingCharacters(in: .whitespaces)
        } else if ["f.cci", "f.next_key", "f.prev_key"].contains(name), !rest.isEmpty {
            argument = rest.map(\.text).joined(separator: " ")
        } else if let first = rest.first {
            // Legacy ParseWmFuncStrArg/GetString consumes one quoted or bare
            // argument. Preserve spaces within one quoted token only.
            argument = first.text
        }
        return action(name: name, argument: argument)
    }

    private static func parseMenuItem(_ line: Line, diagnostics: inout [String]) -> MwmMenuItem? {
        guard !hasUnterminatedQuote(line.text) else {
            diagnostics.append(diagnostic(line, "unterminated quoted string in menu item"))
            return nil
        }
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
                diagnostics.append(diagnostic(line, "invalid client command specification"))
                return nil
            }
            return MwmMenuItem(
                label: "DEFAULT_NAME", mnemonic: nil, accelerator: nil, action: action,
                sourceLocation: "\(line.source):\(line.number)"
            )
        }
        guard let functionIndex = tokens.firstIndex(where: isFunctionToken) else {
            diagnostics.append(diagnostic(line, "menu item has no function; using f.nop"))
            let label = tokens.first.map { $0.text == "no-label" && !$0.quoted ? "" : $0.text } ?? ""
            return MwmMenuItem(
                label: label, mnemonic: nil, accelerator: nil, action: .nop,
                sourceLocation: "\(line.source):\(line.number)"
            )
        }
        var label = ""
        var mnemonic: String?
        var acceleratorParts: [String] = []
        for (offset, token) in tokens[..<functionIndex].enumerated() {
            if offset == 0 {
                label = token.text == "no-label" && !token.quoted ? "" : token.text
            } else if !token.quoted, token.text.hasPrefix("_") {
                let candidate = String(token.text.dropFirst())
                if candidate.count == 1, label.contains(candidate) {
                    mnemonic = candidate
                } else {
                    diagnostics.append(diagnostic(line, "invalid mnemonic specification '\(token.text)' for label '\(label)'"))
                }
            } else {
                acceleratorParts.append(token.text)
            }
        }
        let accelerator = acceleratorParts.joined(separator: " ")
        let parsedAccelerator = accelerator.isEmpty ? nil : parseKeyChord(accelerator)
        if !accelerator.isEmpty, parsedAccelerator == nil {
            diagnostics.append(diagnostic(line, "invalid menu accelerator '\(accelerator)'"))
            return nil
        }
        guard let action = parsedFunction(tokens, at: functionIndex, in: line, diagnostics: &diagnostics) else {
            return nil
        }
        if case .postRootMenu = action {
            diagnostics.append(diagnostic(line, "f.post_rmenu is key-only; skipping menu item"))
            return nil
        }
        if case .postWindowMenu = action {
            diagnostics.append(diagnostic(line, "f.post_wmenu is key/button-only; skipping menu item"))
            return nil
        }
        return MwmMenuItem(
            label: label,
            mnemonic: mnemonic,
            accelerator: parsedAccelerator == nil ? nil : accelerator,
            action: action,
            sourceLocation: "\(line.source):\(line.number)"
        )
    }

    private static func validateMenuReferences(
        menus: inout [String: MwmMenu],
        diagnostics: inout [String]
    ) {
        func reaches(_ start: String, _ target: String, visited: inout Set<String>) -> Bool {
            guard visited.insert(start).inserted, let menu = menus[start] else { return false }
            for item in menu.items {
                guard case .menu(let next) = item.action else { continue }
                if next == target || reaches(next, target, visited: &visited) { return true }
            }
            return false
        }

        for menuName in menus.keys.sorted() {
            guard let menu = menus[menuName] else { continue }
            var items = menu.items
            for index in items.indices {
                guard case .menu(let target) = items[index].action else { continue }
                let location = items[index].sourceLocation ?? "<configuration>"
                if menus[target] == nil {
                    diagnostics.append("\(location): menu '\(menuName)' references missing cascade menu '\(target)'")
                    items[index] = MwmMenuItem(
                        label: items[index].label, mnemonic: items[index].mnemonic,
                        accelerator: items[index].accelerator, action: .nop,
                        sourceLocation: items[index].sourceLocation
                    )
                    continue
                }
                var visited: Set<String> = []
                if target == menuName || reaches(target, menuName, visited: &visited) {
                    diagnostics.append("\(location): cyclic cascade '\(menuName)' -> '\(target)'")
                    items[index] = MwmMenuItem(
                        label: items[index].label, mnemonic: items[index].mnemonic,
                        accelerator: items[index].accelerator, action: .nop,
                        sourceLocation: items[index].sourceLocation
                    )
                }
            }
            menus[menuName] = MwmMenu(name: menuName, items: items)
        }
    }

    /// Splits "mods<Event>detail contexts function" into the chord, contexts and function index.
    private static func splitBinding(
        _ line: Line,
        diagnostics: inout [String]
    ) -> (tokens: [Token], chord: String, contexts: MwmContext, function: Int?)? {
        guard !hasUnterminatedQuote(line.text) else {
            diagnostics.append(diagnostic(line, "unterminated quoted string in binding"))
            return nil
        }
        let tokens = tokenize(line.text)
        guard let chordIndex = tokens.firstIndex(where: { $0.text.contains("<") }) else {
            diagnostics.append(diagnostic(line, "malformed binding"))
            return nil
        }
        let functionIndex = tokens.indices.first(where: { $0 > chordIndex && isFunctionToken(tokens[$0]) })
        let chord = tokens[...chordIndex].map(\.text).joined(separator: " ")
        let contextEnd = functionIndex ?? tokens.endIndex
        guard contextEnd > chordIndex + 1 else {
            diagnostics.append(diagnostic(line, "binding is missing a context"))
            return nil
        }
        let contextText = tokens[(chordIndex + 1)..<contextEnd].map(\.text).joined()
        guard let contexts = parseContexts(contextText) else {
            diagnostics.append(diagnostic(line, "unknown or invalid context '\(contextText)'"))
            return nil
        }
        if functionIndex == nil {
            diagnostics.append(diagnostic(line, "binding has no function; using f.nop"))
        }
        return (tokens, chord, contexts, functionIndex)
    }

    private static func parseKeyBinding(_ line: Line, diagnostics: inout [String]) -> MwmKeyBinding? {
        guard let parts = splitBinding(line, diagnostics: &diagnostics) else { return nil }
        guard let key = parseKeyChord(parts.chord) else {
            diagnostics.append(diagnostic(line, "invalid key specification '\(parts.chord)'"))
            return nil
        }
        let action: MwmAction
        if let function = parts.function {
            guard let parsed = parsedFunction(parts.tokens, at: function, in: line, diagnostics: &diagnostics) else {
                return nil
            }
            action = parsed
        } else { action = .nop }
        if case .separator = action {
            diagnostics.append(diagnostic(line, "f.separator is only valid in a menu; skipping binding"))
            return nil
        }
        if case .title = action {
            diagnostics.append(diagnostic(line, "f.title is only valid in a menu; skipping binding"))
            return nil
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
            diagnostics.append(diagnostic(line, "invalid button specification '\(parts.chord)'"))
            return nil
        }
        let action: MwmAction
        if let function = parts.function {
            guard let parsed = parsedFunction(parts.tokens, at: function, in: line, diagnostics: &diagnostics) else {
                return nil
            }
            action = parsed
        } else { action = .nop }
        if case .separator = action {
            diagnostics.append(diagnostic(line, "f.separator is only valid in a menu; skipping binding"))
            return nil
        }
        if case .title = action {
            diagnostics.append(diagnostic(line, "f.title is only valid in a menu; skipping binding"))
            return nil
        }
        if case .postRootMenu = action {
            diagnostics.append(diagnostic(line, "f.post_rmenu is key-only; skipping button binding"))
            return nil
        }
        return MwmButtonBinding(
            button: chord.button,
            modifiers: chord.modifiers,
            contexts: parts.contexts,
            kind: chord.kind,
            action: action
        )
    }

    private static func parsedFunction(
        _ tokens: [Token],
        at index: Int,
        in line: Line,
        diagnostics: inout [String]
    ) -> MwmAction? {
        let functionName = tokens[index].text.lowercased()
        let argumentExists = tokens.count > index + 1
        let requiresArgument: Set<String> = [
            "f.exec", "f.menu", "f.goto_workspace", "f.create_workspace", "f.delete_workspace",
            "f.change_workspace_title", "f.screen", "f.invoke_command", "f.action",
            "f.send_msg", "f.cci",
        ]
        if requiresArgument.contains(functionName), !argumentExists {
            diagnostics.append(diagnostic(line, "missing argument for '\(functionName)'; skipping record"))
            return nil
        }
        let parsed = parseFunction(tokens, at: index, in: line.text)
        if case .exec(let command) = parsed, command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            diagnostics.append(diagnostic(line, "empty shell command; skipping record"))
            return nil
        }
        if ["f.circle_down", "f.circle_up", "f.next_key", "f.prev_key"].contains(functionName) {
            let argument = tokens.dropFirst(index + 1).map(\.text).joined(separator: " ")
            if !argument.isEmpty, !isValidGroup(argument) {
                diagnostics.append(diagnostic(line, "invalid group argument for '\(functionName)'; skipping record"))
                return nil
            }
        }
        if case .unknown(let name, _) = parsed {
            if ["f.send_msg", "f.cci"].contains(name) {
                diagnostics.append(diagnostic(line, "invalid argument for '\(name)'; skipping record"))
                return nil
            }
            diagnostics.append(diagnostic(line, "unknown or invalid function '\(name)'; using f.nop"))
            return .nop
        }
        return parsed
    }

    public static func parseAction(_ tokens: [String]) -> MwmAction {
        guard let name = tokens.first?.lowercased() else { return .unknown("", nil) }
        let argument = tokens.count > 1 ? tokens.dropFirst().joined(separator: " ") : nil
        return action(name: name, argument: argument)
    }

    private static func action(name: String, argument: String?) -> MwmAction {
        switch name {
        case "f.beep": return .beep
        case "f.circle_down": return .circleDown(parseGroup(argument))
        case "f.circle_up": return .circleUp(parseGroup(argument))
        case "f.cci": return parseCCI(argument) ?? .unknown(name, argument)
        case "f.exec": return .exec(argument ?? "")
        case "f.action": return .desktopAction(argument ?? "")
        case "f.help", "f.help_mode", "f.marquee_selection", "f.set_context", "f.zz_debug":
            return .unknown(name, argument)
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
        case "f.lower": return .lower(argument)
        case "f.maximize": return .maximize
        case "f.menu": return .menu(argument ?? "")
        case "f.minimize": return .minimize
        case "f.move": return .move
        case "f.next_cmap": return .nextColormap
        case "f.next_key": return .nextKey(parseGroup(argument))
        case "f.next_workspace": return .nextWorkspace
        case "f.exit_session": return .exitSession
        case "f.lock_display": return .lockDisplay
        case "f.nop": return .nop
        case "f.occupy_all": return .occupyAllWorkspaces
        case "f.normalize": return .normalize
        case "f.normalize_and_raise": return .normalizeAndRaise(argument)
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
        case "f.prev_key": return .previousKey(parseGroup(argument))
        case "f.prev_workspace": return .previousWorkspace
        case "f.quit_mwm": return .quit
        case "f.raise": return .raise(argument)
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

    private static func parseGroup(_ argument: String?) -> MwmWindowGroup {
        guard let argument else { return .default }
        var group: MwmWindowGroup = []
        for component in argument.lowercased().split(separator: "|", omittingEmptySubsequences: false) {
            switch component.trimmingCharacters(in: .whitespaces) {
            case "icon": group.insert(.icon)
            case "window": group.insert(.window)
            case "transient": group.insert(.transient)
            default: return .default
            }
        }
        return group.isEmpty ? .default : group
    }

    private static func isValidGroup(_ argument: String) -> Bool {
        let groups = argument.lowercased().split(separator: "|", omittingEmptySubsequences: false)
        return !groups.isEmpty && groups.allSatisfy {
            ["icon", "window", "transient"].contains($0.trimmingCharacters(in: .whitespaces))
        }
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
            // Legacy ParseContext maps `frame` to only the frame subcontext;
            // `window` is the union of frame/title/border/app subcontexts.
            case "frame": result.insert(.frame)
            case "title": result.insert(.title)
            case "app": result.insert(.client)
            case "border": result.insert(.resize)
            case "ifkey": result.insert(.ifkey)
            default: return nil
            }
        }
        return result.isEmpty ? nil : result
    }

    private static let modifierMasks: [String: UInt32] = [
        "none": 0, "shift": 1, "lock": 1 << 1, "ctrl": 1 << 2,
        "alt": 1 << 3, "meta": 1 << 3, "mod1": 1 << 3, "mod2": 1 << 4,
        "mod3": 1 << 5, "mod4": 1 << 6, "mod5": 1 << 7,
    ]

    private static func parseModifiers(_ text: String) -> UInt32? {
        var modifiers: UInt32 = 0
        for token in text.lowercased().split(whereSeparator: { $0.isWhitespace }) {
            let negated = token.hasPrefix("~")
            let name = String(negated ? token.dropFirst() : token[...])
            guard let mask = modifierMasks[name] else { return nil }
            if negated { modifiers &= ~mask } else { modifiers |= mask }
        }
        return modifiers
    }

    public static func parseKeyChord(_ text: String) -> (name: String, modifiers: UInt32)? {
        guard let open = text.firstIndex(of: "<"), let close = text[ text.index(after: open)... ].firstIndex(of: ">"),
              String(text[text.index(after: open)..<close]).lowercased() == "key",
              let modifiers = parseModifiers(String(text[..<open])) else { return nil }
        let detail = text[text.index(after: close)...]
        guard !detail.isEmpty else { return nil }
        let name = String(detail).trimmingCharacters(in: .whitespaces)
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

    /// Joins backslash continuations and drops legacy full-line comments.
    private static func logicalLines(_ input: [PhysicalLine]) -> [Line] {
        var result: [Line] = []
        var pending = ""
        var pendingNumber = 0
        var pendingSource = "<string>"
        var continuing = false
        for physical in input {
            var line = physical.text.replacingOccurrences(of: "\r", with: "")
            if !continuing {
                pendingNumber = physical.number
                pendingSource = physical.source
            }
            let continuation = line.trimmingCharacters(in: .whitespaces).hasSuffix("\\")
            if continuation {
                let lastNonWhitespace = line.lastIndex(where: { !$0.isWhitespace })!
                line.remove(at: lastNonWhitespace)
                pending += line
                continuing = true
                continue
            }
            line = pending + line
            pending = ""
            continuing = false
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("!") || trimmed.hasPrefix("#") { continue }
            result.append(Line(source: pendingSource, number: pendingNumber, text: trimmed))
        }
        let trailing = pending.trimmingCharacters(in: .whitespaces)
        if !trailing.isEmpty {
            result.append(Line(source: pendingSource, number: pendingNumber, text: trailing))
        }
        return result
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
        _ input: [PhysicalLine],
        baseDirectory: URL?,
        includeStack: Set<URL>,
        depth: Int
    ) -> (lines: [PhysicalLine], diagnostics: [String]) {
        var result: [PhysicalLine] = []
        var diagnostics: [String] = []
        var index = 0
        var blockDepth = 0
        while index < input.count {
            let line = input[index]
            index += 1
            let trimmed = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
            let lower = trimmed.lowercased()
            let isInclude = lower == "include" || lower.hasPrefix("include ") || lower.hasPrefix("include\t")
            guard blockDepth == 0, isInclude else {
                result.append(line)
                if trimmed == "{" { blockDepth += 1 }
                else if trimmed == "}" { blockDepth = max(0, blockDepth - 1) }
                else if trimmed.hasSuffix("{") { blockDepth += 1 }
                continue
            }

            var includePaths: [String] = []
            let inlinePath = trimmed.dropFirst("include".count)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !inlinePath.isEmpty {
                if let pathToken = tokenize(inlinePath).first {
                    includePaths.append(pathToken.text)
                } else {
                    diagnostics.append("\(line.source):\(line.number): include is missing a filename")
                }
            } else {
                while index < input.count && isConfigurationCommentOrBlank(input[index].text) { index += 1 }
                guard index < input.count, input[index].text.trimmingCharacters(in: .whitespaces) == "{" else {
                    diagnostics.append("\(line.source):\(line.number): include block expected '{'")
                    continue
                }
                index += 1
                var closed = false
                while index < input.count {
                    let includeLine = input[index]
                    index += 1
                    let entry = includeLine.text.trimmingCharacters(in: .whitespacesAndNewlines)
                    if entry == "}" {
                        closed = true
                        break
                    }
                    guard !isConfigurationCommentOrBlank(includeLine.text) else { continue }
                    guard let pathToken = tokenize(entry).first else { continue }
                    includePaths.append(pathToken.text)
                }
                if !closed {
                    diagnostics.append("\(line.source):\(line.number): unterminated include block")
                }
            }
            guard !includePaths.isEmpty else {
                diagnostics.append("\(line.source):\(line.number): include block has no filenames")
                continue
            }
            for pathToken in includePaths {
                let expandedPath = expandEnvironmentPath(pathToken)
                let unresolvedURL = URL(fileURLWithPath: expandedPath, relativeTo: baseDirectory)
                let url = unresolvedURL.standardizedFileURL
                guard !expandedPath.isEmpty else {
                    diagnostics.append("\(line.source):\(line.number): include filename '\(pathToken)' expanded to an empty path")
                    continue
                }
                guard !includeStack.contains(url) else {
                    diagnostics.append("\(line.source):\(line.number): cyclic include '\(url.path)'")
                    continue
                }
                guard depth < 32 else {
                    diagnostics.append("\(line.source):\(line.number): include nesting limit exceeded at '\(url.path)'")
                    continue
                }
                let included: String
                do {
                    included = try String(contentsOf: url, encoding: .utf8)
                } catch {
                    diagnostics.append("\(line.source):\(line.number): cannot read include '\(url.path)': \(error.localizedDescription)")
                    continue
                }
                var nestedStack = includeStack
                nestedStack.insert(url)
                let nestedLines = included.components(separatedBy: .newlines).enumerated().map {
                    PhysicalLine(source: url.path, number: $0.offset + 1, text: $0.element)
                }
                let nested = expandIncludes(
                    nestedLines,
                    baseDirectory: baseDirectory,
                    includeStack: nestedStack,
                    depth: depth + 1
                )
                result.append(contentsOf: nested.lines)
                diagnostics.append(contentsOf: nested.diagnostics)
            }
        }
        return (result, diagnostics)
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
