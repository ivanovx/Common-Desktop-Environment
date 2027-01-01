import Foundation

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
        try load(
            userFile: userFile,
            systemFiles: systemFile.map { [$0] } ?? [],
            implementation: implementation
        )
    }

    public static func load(
        userFile: URL? = nil,
        systemFiles: [URL],
        implementation: MwmImplementation = .mwm
    ) throws -> MwmConfiguration {
        var configuration = builtin
        for file in systemFiles + [userFile].compactMap({ $0 }) {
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

}
