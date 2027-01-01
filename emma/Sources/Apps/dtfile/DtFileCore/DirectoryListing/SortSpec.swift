public struct SortSpec: Equatable, Sendable {
    public var order: SortOrder = .alphabetical
    public var direction: SortDirection = .ascending
    public init(order: SortOrder = .alphabetical, direction: SortDirection = .ascending) {
        self.order = order; self.direction = direction
    }

    /// Реда по `order`; при равенство – по име. „..“ остава винаги първо.
    public func sorted(_ entries: [FileEntry]) -> [FileEntry] {
        func nameLess(_ a: FileEntry, _ b: FileEntry) -> Bool {
            let r = a.name.compare(b.name, options: [.caseInsensitive])
            return r == .orderedSame ? a.name < b.name : r == .orderedAscending
        }
        func primaryLess(_ a: FileEntry, _ b: FileEntry) -> Bool? {
            switch order {
            case .alphabetical: return nil
            case .fileType: return a.type == b.type ? nil : a.type.rawValue < b.type.rawValue
            case .date: return a.modified == b.modified ? nil : a.modified < b.modified
            case .size: return a.size == b.size ? nil : a.size < b.size
            }
        }
        let parent = entries.filter { $0.name == ".." || $0.name == "." }
        var rest = entries.filter { $0.name != ".." && $0.name != "." }
        rest.sort { a, b in
            let asc: Bool
            if let p = primaryLess(a, b) { asc = p } else { asc = nameLess(a, b) }
            if direction == .ascending { return asc }
            // descending: обръща сравнението, но не за равните
            if let p = primaryLess(b, a) { return p }
            return nameLess(b, a)
        }
        return parent.sorted { $0.name < $1.name } + rest
    }
}
