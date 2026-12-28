import Foundation

/// A window menu with the commands that clients added (_MOTIF_WM_*_COMMAND)
/// in the places its `CCI` entries give them, or at the end without any.
public struct ClientCommandMenu {
    public private(set) var menu: MwmMenu
    /// The menus that `.menu` actions of cascaded commands name.
    public private(set) var submenus: [String: MwmMenu] = [:]
    /// The names of commands whose parents do not exist or form a circle.
    public private(set) var invalidCommands: [String] = []

    private struct Template {
        let index: Int
        let item: MwmMenuItem
        let modifier: String
        let pattern: [String]
        var wildcards: Int { pattern.count { $0 == "*" } }

        init?(_ index: Int, _ item: MwmMenuItem) {
            guard case .cci(let modifier, let entries) = item.action else { return nil }
            self.index = index
            self.item = item
            self.modifier = modifier
            pattern = entries.map { String($0.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces) }
        }

        /// Fewer wildcards first, then those that have them later, then the
        /// order in the menu.
        func isMoreSpecific(than other: Template) -> Bool {
            if wildcards != other.wildcards { return wildcards < other.wildcards }
            for (own, others) in zip(pattern, other.pattern) where (own == "*") != (others == "*") {
                return own != "*"
            }
            return index < other.index
        }

        /// `*` stands for one or more names.
        func matches(_ path: [String]) -> Bool {
            func match(_ patternIndex: Int, _ pathIndex: Int) -> Bool {
                if patternIndex == pattern.count { return pathIndex == path.count }
                guard pathIndex < path.count else { return false }
                if pattern[patternIndex] == "*" {
                    return (pathIndex..<path.count).contains { match(patternIndex + 1, $0 + 1) }
                }
                return pattern[patternIndex] == path[pathIndex] && match(patternIndex + 1, pathIndex + 1)
            }
            return match(0, 0)
        }
    }

    /// `client` is nil for the root menu.
    public init(expanding menu: MwmMenu, with registry: ClientCommandRegistry, for client: UInt32?) {
        self.menu = menu
        let commands = (client.map(registry.menuItems) ?? registry.rootMenuItems()).filter { $0.isEnabled(for: client) }
        let templates = menu.items.enumerated().compactMap { Template($0.offset, $0.element) }
        guard !templates.isEmpty else {
            let added = commands.map { item(for: $0, among: commands) }
            self.menu = MwmMenu(name: menu.name, items: menu.items + added)
            return
        }
        var matches: [Int: [MwmMenuItem]] = [:]
        for command in commands {
            guard let path = path(of: command, in: registry) else { continue }
            let candidates = templates.filter { $0.matches(path) }
            guard let best = candidates.min(by: { $0.isMoreSpecific(than: $1) }), best.modifier != "exclude" else { continue }
            let cascades = best.modifier == "cascade" || best.modifier == "delimit_cascade"
            matches[best.index, default: []].append(item(for: command, among: commands, template: best.item, cascades: cascades))
        }
        self.menu = MwmMenu(name: menu.name, items: Self.fill(menu, with: matches))
    }

    /// `menu` with each `CCI` entry replaced by the commands that go there.
    private static func fill(_ menu: MwmMenu, with matches: [Int: [MwmMenuItem]]) -> [MwmMenuItem] {
        let separator = MwmMenuItem(label: "", mnemonic: nil, accelerator: nil, action: .separator)
        return menu.items.enumerated().flatMap { index, item -> [MwmMenuItem] in
            guard case .cci(let modifier, _) = item.action else { return [item] }
            guard let expanded = matches[index] else { return [] }
            let isDelimited = ["delimit", "delimit_inline", "delimit_cascade"].contains(modifier)
            return isDelimited ? [separator] + expanded + [separator] : expanded
        }
    }

    private mutating func item(
        for command: ClientCommand, among commands: [ClientCommand], template: MwmMenuItem? = nil,
        cascades: Bool = false, ancestors: Set<UInt32> = []
    ) -> MwmMenuItem {
        var action = MwmAction.clientCommand(command.id)
        let children = commands.filter { $0.parent == command.id && !ancestors.contains($0.id) }
        if cascades, !children.isEmpty {
            let name = "__mwm_cci_\(command.id)"
            var items: [MwmMenuItem] = []
            for child in children {
                items.append(item(for: child, among: commands, cascades: true, ancestors: ancestors.union([command.id])))
            }
            submenus[name] = MwmMenu(name: name, items: items)
            action = .menu(name)
        }
        let label = template.flatMap { $0.label == "DEFAULT_NAME" ? nil : $0.label } ?? command.label
        return MwmMenuItem(label: label, mnemonic: template?.mnemonic, accelerator: template?.accelerator, action: action)
    }

    /// The names from the topmost parent to `command`.
    private mutating func path(of command: ClientCommand, in registry: ClientCommandRegistry) -> [String]? {
        var path = [command.name]
        var parent = command.parent
        var visited: Set<UInt32> = [command.id]
        while parent != 0 {
            guard visited.insert(parent).inserted, let ancestor = registry.command(parent) else {
                invalidCommands.append(command.name)
                return nil
            }
            path.append(ancestor.name)
            parent = ancestor.parent
        }
        return path.reversed()
    }
}
