public struct WorkspaceState: Equatable, Sendable {
    public static let maximumCount = 64
    public private(set) var names: [String]
    public var count: Int { names.count }
    public private(set) var current: Int

    public init(count: Int = 4, current: Int = 0, names: [String]? = nil) {
        let safeCount = min(max(count, 1), Self.maximumCount)
        if let names, !names.isEmpty {
            self.names = Array(names.prefix(safeCount))
            while self.names.count < safeCount {
                self.names.append("Workspace \(self.names.count + 1)")
            }
        } else {
            self.names = (0..<safeCount).map { "Workspace \($0 + 1)" }
        }
        self.current = min(max(current, 0), safeCount - 1)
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
        return names[index]
    }

    public func index(named name: String) -> Int? {
        let normalized = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return names.firstIndex { $0.caseInsensitiveCompare(normalized) == .orderedSame }
    }

    @discardableResult
    public mutating func create(named name: String) -> Int? {
        let normalized = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard count < Self.maximumCount,
              !normalized.isEmpty, index(named: normalized) == nil else { return nil }
        names.append(normalized)
        return names.count - 1
    }

    @discardableResult
    public mutating func rename(at index: Int, to name: String) -> Bool {
        let normalized = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard contains(index), !normalized.isEmpty,
              names.indices.allSatisfy({ $0 == index || names[$0].caseInsensitiveCompare(normalized) != .orderedSame })
        else { return false }
        names[index] = normalized
        return true
    }

    @discardableResult
    public mutating func delete(at index: Int) -> Bool {
        guard count > 1, contains(index) else { return false }
        names.remove(at: index)
        if current == index {
            // CDE DeleteWorkspace chooses the following workspace, wrapping
            // from the last workspace to the first, before removing this one.
            current = index < count ? index : 0
        } else if current > index {
            current -= 1
        }
        return true
    }
}
