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
        let c = Calendar.current.dateComponents([.hour, .minute, .second], from: date)
        let h = Double((c.hour ?? 0) % 12), m = Double(c.minute ?? 0), s = Double(c.second ?? 0)
        return ((h + m / 60) * 30, (m + s / 60) * 6)
    }
}

// MARK: - Часовник / дата

/// Източник на „тиктакане“ за контролите `clock` и `date`.
public actor ClockCollector {
    public private(set) var now = Date()
    public init() {}

    public func tick() -> Date {
        now = Date()
        return now
    }

    /// Поток от стойности на часовника. Обновява се веднъж в минута, за да
    /// съответства на LCD панела без секунди и да не прерисува панела излишно.
    public nonisolated func updates() -> AsyncStream<Date> {
        AsyncStream { continuation in
            let task = Task {
                while !Task.isCancelled {
                    continuation.yield(await self.tick())
                    let second = Calendar.current.component(.second, from: Date())
                    try? await Task.sleep(for: .seconds(max(1, 60 - second)))
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

// MARK: - Поща / файл (MONITOR_TYPE mail|file)

public struct FileStatus: Equatable, Sendable {
    public var exists: Bool
    public var size: UInt64
    public var modified: Date?
    /// „Има съдържание“ – индикаторът за нова поща / променен файл.
    public var hasContent: Bool { exists && size > 0 }
    public init(exists: Bool, size: UInt64, modified: Date?) {
        self.exists = exists; self.size = size; self.modified = modified
    }
}

public enum MailboxLocator {
    public static func defaultPath(environment: [String: String] = ProcessInfo.processInfo.environment) -> String {
        if let m = environment["MAIL"], !m.isEmpty { return m }
        let user = environment["USER"] ?? environment["LOGNAME"] ?? NSUserName()
        for base in ["/var/mail", "/var/spool/mail"] {
            let p = "\(base)/\(user)"
            if FileManager.default.fileExists(atPath: p) { return p }
        }
        return "/var/mail/\(user)"
    }
}

public actor FileStatusMonitor {
    public let path: String
    public private(set) var last: FileStatus

    public init(path: String) {
        self.path = path
        self.last = Self.stat(path)
    }

    static func stat(_ path: String) -> FileStatus {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: path) else {
            return FileStatus(exists: false, size: 0, modified: nil)
        }
        let size = (attrs[.size] as? NSNumber)?.uint64Value ?? 0
        return FileStatus(exists: true, size: size, modified: attrs[.modificationDate] as? Date)
    }

    public func poll() -> FileStatus {
        last = Self.stat(path)
        return last
    }

    /// Излъчва само при промяна (и веднъж в началото).
    public nonisolated func updates(every seconds: Double = 5) -> AsyncStream<FileStatus> {
        AsyncStream { continuation in
            let task = Task {
                var previous: FileStatus?
                while !Task.isCancelled {
                    let s = await self.poll()
                    if s != previous { continuation.yield(s); previous = s }
                    try? await Task.sleep(for: .seconds(seconds))
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

// MARK: - Натоварване / батерия

public struct SystemStats: Equatable, Sendable {
    public var load1: Double?
    public var batteryPercent: Int?
    public var batteryCharging: Bool?
    public init(load1: Double? = nil, batteryPercent: Int? = nil, batteryCharging: Bool? = nil) {
        self.load1 = load1; self.batteryPercent = batteryPercent; self.batteryCharging = batteryCharging
    }

    public var summary: String {
        var parts: [String] = []
        if let l = load1 { parts.append(String(format: "load %.2f", l)) }
        if let b = batteryPercent { parts.append("bat \(b)%" + (batteryCharging == true ? "+" : "")) }
        return parts.joined(separator: "  ")
    }
}

public actor SystemStatsCollector {
    public init() {}

    public func sample() -> SystemStats {
        var s = SystemStats()
        if let text = try? String(contentsOfFile: "/proc/loadavg", encoding: .utf8),
           let first = text.split(separator: " ").first {
            s.load1 = Double(first)
        }
        let base = "/sys/class/power_supply"
        if let names = try? FileManager.default.contentsOfDirectory(atPath: base) {
            for n in names.sorted() where n.hasPrefix("BAT") {
                let cap = try? String(contentsOfFile: "\(base)/\(n)/capacity", encoding: .utf8)
                if let c = cap.flatMap({ Int($0.trimmingCharacters(in: .whitespacesAndNewlines)) }) {
                    s.batteryPercent = c
                    let st = try? String(contentsOfFile: "\(base)/\(n)/status", encoding: .utf8)
                    s.batteryCharging = st?.trimmingCharacters(in: .whitespacesAndNewlines) == "Charging"
                    break
                }
            }
        }
        return s
    }

    public nonisolated func updates(every seconds: Double = 5) -> AsyncStream<SystemStats> {
        AsyncStream { continuation in
            let task = Task {
                while !Task.isCancelled {
                    continuation.yield(await self.sample())
                    try? await Task.sleep(for: .seconds(seconds))
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
