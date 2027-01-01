public enum DesktopApplicationCategory: String, CaseIterable, Sendable {
    case accessories = "Accessories"
    case games = "Games"
    case graphics = "Graphics"
    case internet = "Internet"
    case multimedia = "Multimedia"
    case office = "Office"
    case programming = "Programming"
    case systemTools = "System Tools"
    case education = "Education"
    case science = "Science"
    case settings = "Settings"
    case other = "Other"

    public static func category(for values: [String]) -> DesktopApplicationCategory {
        let values = Set(values)
        if values.contains("Utility") { return .accessories }
        if values.contains("Game") { return .games }
        if values.contains("Graphics") { return .graphics }
        if values.contains("Network") { return .internet }
        if ["AudioVideo", "Audio", "Video"].contains(where: values.contains) { return .multimedia }
        if values.contains("Office") { return .office }
        if values.contains("Development") { return .programming }
        if values.contains("System") { return .systemTools }
        if values.contains("Education") { return .education }
        if values.contains("Science") { return .science }
        if values.contains("Settings") { return .settings }
        return .other
    }
}
