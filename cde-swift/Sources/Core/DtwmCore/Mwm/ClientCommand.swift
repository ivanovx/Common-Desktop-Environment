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
