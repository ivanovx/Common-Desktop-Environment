import Foundation

public enum SizeText {
    /// "512 KB", "14.2 MB", "3.1 GB".
    public static func format(_ bytes: Int) -> String {
        let value = Double(bytes)
        if value >= 1_073_741_824 { return String(format: "%.1f GB", value / 1_073_741_824) }
        if value >= 1_048_576 { return String(format: "%.1f MB", value / 1_048_576) }
        return "\(bytes / 1024) KB"
    }
}
