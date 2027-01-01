import EDSVersion
import DtPanelCore
import Foundation
#if canImport(Glibc)
import Glibc
#endif

/// What the About page tells: the desktop, the system it runs on, and the
/// versions of the libraries it uses, as they are loaded now.
public struct SystemInfo {
    /// Where /etc/os-release, /proc and /sys are read (tests point it elsewhere).
    public var root: String

    public init(root: String = ProcessInfo.processInfo.environment["EDS_SYSFS_ROOT"] ?? "") {
        self.root = root
    }

    // MARK: the desktop

    public var desktop: [InfoRow] {
        [
            InfoRow("Desktop", EDSVersion.name),
            InfoRow("Version", EDSVersion.string),
            InfoRow("Author", EDSVersion.author),
            InfoRow("Copyright", EDSVersion.copyright),
            InfoRow("Written in", "Swift " + Self.swiftVersion),
        ]
    }

    /// The compiler that built this program.
    public static var swiftVersion: String {
        #if compiler(>=7.0)
        return "7.0 or later"
        #elseif compiler(>=6.5)
        return "6.5"
        #elseif compiler(>=6.4)
        return "6.4"
        #elseif compiler(>=6.3)
        return "6.3"
        #elseif compiler(>=6.2)
        return "6.2"
        #elseif compiler(>=6.1)
        return "6.1"
        #else
        return "6.0"
        #endif
    }

    // MARK: the system

    public var system: [InfoRow] {
        var rows: [InfoRow] = []
        if let name = operatingSystem { rows.append(InfoRow("Operating system", name)) }
        var names = utsname()
        if uname(&names) == 0 {
            func field<T>(_ value: T) -> String {
                withUnsafeBytes(of: value) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
            }
            rows.append(InfoRow("Kernel", field(names.sysname) + " " + field(names.release)))
            rows.append(InfoRow("Architecture", field(names.machine)))
            rows.append(InfoRow("Computer name", field(names.nodename)))
        }
        if let cpu = processor { rows.append(InfoRow("Processor", cpu)) }
        if let memory { rows.append(InfoRow("Memory", memory)) }
        if let uptime { rows.append(InfoRow("Running for", uptime)) }
        return rows
    }

    private func read(_ path: String) -> String? {
        try? String(contentsOfFile: root + path, encoding: .utf8)
    }

    /// PRETTY_NAME of os-release.
    public var operatingSystem: String? {
        guard let text = read("/etc/os-release") ?? read("/usr/lib/os-release") ?? read("/var/run/os-release") else { return nil }
        let values = Self.keyValues(text)
        return values["PRETTY_NAME"] ?? values["NAME"].map { [$0, values["VERSION"]].compactMap { $0 }.joined(separator: " ") }
    }

    /// `KEY=value` lines, quotes taken off.
    public static func keyValues(_ text: String) -> [String: String] {
        var values: [String: String] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            guard let equals = line.firstIndex(of: "=") else { continue }
            var value = line[line.index(after: equals)...].trimmingCharacters(in: .whitespaces)
            if value.count >= 2, let first = value.first, first == "\"" || first == "'", value.last == first {
                value = String(value.dropFirst().dropLast())
            }
            values[String(line[..<equals])] = value
        }
        return values
    }

    /// The kernel answers through sysctl where there is no /proc (the BSDs).
    private var usesSysctl: Bool { root.isEmpty && read("/proc/meminfo") == nil }

    public var processor: String? {
        if usesSysctl, let model = Sysctl.string("hw.model") {
            let count = Sysctl.integer("hw.ncpu") ?? 1
            return count > 1 ? "\(model) × \(count)" : model
        }
        guard let text = read("/proc/cpuinfo") else { return nil }
        let lines = text.split(whereSeparator: \.isNewline)
        let count = lines.filter { $0.hasPrefix("processor") }.count
        guard let model = lines.first(where: { $0.hasPrefix("model name") || $0.hasPrefix("Model") }),
              let colon = model.firstIndex(of: ":") else { return nil }
        let name = model[model.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            .split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
        return count > 1 ? "\(name) × \(count)" : name
    }

    public var memory: String? {
        if usesSysctl, let bytes = Sysctl.integer("hw.physmem") {
            return String(format: "%.1f GiB", Double(bytes) / 1_073_741_824)
        }
        guard let text = read("/proc/meminfo"),
              let line = text.split(whereSeparator: \.isNewline).first(where: { $0.hasPrefix("MemTotal:") }),
              let kilobytes = Double(line.split(separator: " ").dropFirst().first ?? "") else { return nil }
        return String(format: "%.1f GiB", kilobytes / 1_048_576)
    }

    public var uptime: String? {
        // kern.boottime is a struct timeval: its seconds come first.
        if usesSysctl, let boot = Sysctl.data("kern.boottime"), boot.count >= 8 {
            let seconds = boot.withUnsafeBytes { $0.loadUnaligned(as: Int64.self) }
            return Self.duration(max(0, Int(Date().timeIntervalSince1970) - Int(seconds)))
        }
        guard let text = read("/proc/uptime"), let seconds = Double(text.split(separator: " ").first ?? "") else {
            return nil
        }
        return Self.duration(Int(seconds))
    }

    public static func duration(_ seconds: Int) -> String {
        let days = seconds / 86400, hours = seconds % 86400 / 3600, minutes = seconds % 3600 / 60
        var parts: [String] = []
        if days > 0 { parts.append("\(days) day" + (days == 1 ? "" : "s")) }
        if hours > 0 { parts.append("\(hours) hour" + (hours == 1 ? "" : "s")) }
        if days == 0 { parts.append("\(minutes) minute" + (minutes == 1 ? "" : "s")) }
        return parts.joined(separator: ", ")
    }

    // MARK: the libraries

    /// The libraries the desktop uses, with the versions loaded: asked of
    /// each library itself, so it is what runs and not what was built.
    public var libraries: [InfoRow] {
        LibraryProbe.all.map { InfoRow($0.name, $0.version() ?? "not installed") }
    }
}
