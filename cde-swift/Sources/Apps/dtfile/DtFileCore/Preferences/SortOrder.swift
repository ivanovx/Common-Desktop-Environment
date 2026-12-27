public enum SortOrder: String, Sendable, CaseIterable {
    case alphabetical, fileType = "file_type", date, size
    public var next: SortOrder {
        let all = Self.allCases
        return all[(all.firstIndex(of: self)! + 1) % all.count]
    }
}
