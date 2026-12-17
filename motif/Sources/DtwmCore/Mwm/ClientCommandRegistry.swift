public struct ClientCommand: Sendable, Hashable {
    public let id: UInt32
    public let selectionOwner: UInt32
    public let parent: UInt32
    public let name: String
    public var label: String
    public var notifyWindow: UInt32
    public var enabled: Bool
    public var enabledInRootMenu: Bool
    public var explicitlyEnabledClients: Set<UInt32>
    public var explicitlyDisabledClients: Set<UInt32>
    public var includedInRootMenu: Bool
    public var includedClients: Set<UInt32>

    public init(
        id: UInt32,
        selectionOwner: UInt32,
        parent: UInt32 = 0,
        name: String,
        label: String,
        notifyWindow: UInt32
    ) {
        self.id = id
        self.selectionOwner = selectionOwner
        self.parent = parent
        self.name = name
        self.label = label
        self.notifyWindow = notifyWindow
        enabled = true
        enabledInRootMenu = true
        explicitlyEnabledClients = []
        explicitlyDisabledClients = []
        includedInRootMenu = false
        includedClients = []
    }

    public func isEnabled(for client: UInt32?) -> Bool {
        guard let client, client != 0 else { return enabledInRootMenu }
        if explicitlyEnabledClients.contains(client) { return true }
        if explicitlyDisabledClients.contains(client) { return false }
        return enabled
    }
}

public final class ClientCommandRegistry {
    public private(set) var commands: [UInt32: ClientCommand] = [:]

    public init() {}

    public func define(
        id: UInt32,
        selectionOwner: UInt32,
        parent: UInt32,
        name: String,
        label: String,
        notifyWindow: UInt32
    ) {
        for duplicate in commands.values where duplicate.name == name {
            commands.removeValue(forKey: duplicate.id)
        }
        commands[id] = ClientCommand(
            id: id,
            selectionOwner: selectionOwner,
            parent: parent,
            name: name,
            label: label,
            notifyWindow: notifyWindow
        )
    }

    public func remove(_ id: UInt32) {
        commands.removeValue(forKey: id)
        for childID in commands.values.filter({ $0.parent == id }).map(\.id) {
            remove(childID)
        }
    }

    public func setEnabled(_ enabled: Bool, id: UInt32, for client: UInt32?) {
        guard var command = commands[id] else { return }
        if let client, client == 0 {
            command.enabledInRootMenu = enabled
        } else if let client, client != UInt32.max {
            if enabled {
                command.explicitlyDisabledClients.remove(client)
                command.explicitlyEnabledClients.insert(client)
            } else {
                command.explicitlyEnabledClients.remove(client)
                command.explicitlyDisabledClients.insert(client)
            }
        } else {
            command.enabled = enabled
            command.explicitlyEnabledClients.removeAll()
            command.explicitlyDisabledClients.removeAll()
        }
        commands[id] = command
    }

    public func rename(_ id: UInt32, to label: String) {
        guard var command = commands[id] else { return }
        command.label = label
        commands[id] = command
    }

    public func include(_ id: UInt32, client: UInt32) {
        guard var command = commands[id] else { return }
        if client == 0 {
            command.includedInRootMenu = true
        } else {
            command.includedClients.insert(client)
        }
        commands[id] = command
    }

    public func rootMenuItems() -> [ClientCommand] {
        commands.values.filter(\.includedInRootMenu).sorted {
            $0.name < $1.name
        }
    }

    public func menuItems(for client: UInt32) -> [ClientCommand] {
        commands.values.filter {
            $0.includedClients.contains(client) || $0.includedClients.contains(UInt32.max)
        }.sorted { $0.name < $1.name }
    }

    public func command(_ id: UInt32) -> ClientCommand? { commands[id] }
}
