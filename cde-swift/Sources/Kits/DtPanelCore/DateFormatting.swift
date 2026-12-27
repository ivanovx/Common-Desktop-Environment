import CDEText
import Foundation

// MARK: - Форматиране на дата (DATE_FORMAT е strftime формат)

public enum DateFormatting {
    /// CDE използва `%b%n%e` (месец / ден на два реда), ако DATE_FORMAT не е зададен.
    public static let defaultDateFormat = "%b%n%e"

    public static func format(_ date: Date, _ format: String?) -> String {
        var t = time_t(date.timeIntervalSince1970)
        var parts = tm()
        localtime_r(&t, &parts)
        var buffer = [CChar](repeating: 0, count: 256)
        let n = strftime(&buffer, buffer.count, format ?? defaultDateFormat, &parts)
        guard n > 0 else { return "" }
        return String(decoding: buffer[0..<n].map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    /// Ъгли на стрелките на аналогов часовник (в градуси по часовниковата стрелка от 12:00).
    public static func clockAngles(_ date: Date) -> (hour: Double, minute: Double) {
        let c = TimeText.localTime(date.timeIntervalSince1970)
        let h = Double(c.tm_hour % 12), m = Double(c.tm_min), s = Double(c.tm_sec)
        return ((h + m / 60) * 30, (m + s / 60) * 6)
    }
}
