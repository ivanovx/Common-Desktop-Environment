/// Ресурсите `view`, `order`, `direction` (Prefs.h) и техните имена от man страницата.
public enum ViewMode: String, Sendable, CaseIterable {
    case noIcon = "no_icon", largeIcon = "large_icon", smallIcon = "small_icon", attributes = "attributes"
    public var next: ViewMode {
        let all = Self.allCases
        return all[(all.firstIndex(of: self)! + 1) % all.count]
    }
}
