public struct WorkspaceState: Equatable, Sendable {
    public let count: Int
    public private(set) var current: Int

    public init(count: Int = 4, current: Int = 0) {
        self.count = max(count, 1)
        self.current = min(max(current, 0), max(count, 1) - 1)
    }

    @discardableResult
    public mutating func select(_ index: Int) -> Bool {
        guard (0..<count).contains(index) else { return false }
        current = index
        return true
    }

    public func contains(_ index: Int) -> Bool {
        (0..<count).contains(index)
    }

    public func name(for index: Int) -> String? {
        guard contains(index) else { return nil }
        return "Workspace \(index + 1)"
    }
}
