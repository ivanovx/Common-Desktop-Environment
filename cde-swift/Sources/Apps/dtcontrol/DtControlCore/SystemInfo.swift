import CDEVersion
import DtPanelCore
import Foundation
#if canImport(Glibc)
import Glibc
#endif

/// One line of the About page: a name and what it is.
public struct InfoRow: Equatable, Sendable {
    public var name: String
    public var value: String

    public init(_ name: String, _ value: String) {
        self.name = name
        self.value = value
    }
}

/// What the About page tells: the desktop, the system it runs on, and the
/// versions of the libraries it uses, as they are loaded now.
public struct SystemInfo {
    /// Where /etc/os-release, /proc and /sys are read (tests point it elsewhere).
    public var root: String

    public init(root: String = ProcessInfo.processInfo.environment["CDE_SYSFS_ROOT"] ?? "") {
        self.root = root
    }

    // MARK: the desktop

    public var desktop: [InfoRow] {
        [
            InfoRow("Desktop", CDEVersion.name),
            InfoRow("Version", CDEVersion.string),
            InfoRow("Author", CDEVersion.author),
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

/// Asks a shared library for its version, by opening it.
public struct LibraryProbe: Sendable {
    public let name: String
    let files: [String]
    let read: @Sendable (UnsafeMutableRawPointer) -> String?

    public func version() -> String? {
        for file in files {
            guard let handle = dlopen(file, RTLD_LAZY | RTLD_LOCAL) else { continue }
            defer { dlclose(handle) }
            if let version = read(handle) { return version }
        }
        return nil
    }

    private static func symbol<T>(_ handle: UnsafeMutableRawPointer, _ name: String, as type: T.Type) -> T? {
        dlsym(handle, name).map { unsafeBitCast($0, to: type) }
    }

    private static func string(_ handle: UnsafeMutableRawPointer, _ function: String) -> String? {
        typealias Function = @convention(c) () -> UnsafePointer<CChar>?
        return symbol(handle, function, as: Function.self).flatMap { $0() }.map { String(cString: $0) }
    }

    private static func integer(_ handle: UnsafeMutableRawPointer, _ variable: String) -> Int? {
        dlsym(handle, variable).map { Int($0.assumingMemoryBound(to: Int32.self).pointee) }
    }

    /// 21400 as "2.14.0", for fontconfig's encoding.
    public static func dotted(_ value: Int, _ divisors: [Int] = [10000, 100]) -> String {
        var parts: [Int] = [], rest = value
        for divisor in divisors {
            parts.append(rest / divisor)
            rest %= divisor
        }
        return (parts + [rest]).map(String.init).joined(separator: ".")
    }

    public static let all: [LibraryProbe] = [
        LibraryProbe(name: "Motif (libXm)", files: ["libXm.so.4", "libXm.so"]) { handle in
            // xmUseVersion is 1000 * major + minor: 2003 for 2.3.
            integer(handle, "xmUseVersion").map { "\($0 / 1000).\($0 % 1000)" }
        },
        LibraryProbe(name: "Xlib (libX11)", files: ["libX11.so.6", "libX11.so"]) { _ in "installed" },
        LibraryProbe(name: "Xpm", files: ["libXpm.so.4", "libXpm.so"]) { handle in
            typealias Function = @convention(c) () -> Int32
            return symbol(handle, "XpmLibraryVersion", as: Function.self).map {
                // 30411 is 3.4k: major * 10000 + minor * 100 + patch letter.
                let value = Int($0()), patch = value % 100
                return "\(value / 10000).\(value / 100 % 100)" + (patch > 0 ? String(UnicodeScalar(UInt8(96 + min(patch, 26)))) : "")
            }
        },
        LibraryProbe(name: "cairo", files: ["libcairo.so.2", "libcairo.so"]) { string($0, "cairo_version_string") },
        LibraryProbe(name: "Pango", files: ["libpango-1.0.so.0", "libpango-1.0.so"]) { string($0, "pango_version_string") },
        LibraryProbe(name: "librsvg", files: ["librsvg-2.so.2", "librsvg-2.so"]) { handle in
            guard let major = integer(handle, "rsvg_major_version"), let minor = integer(handle, "rsvg_minor_version"),
                  let micro = integer(handle, "rsvg_micro_version") else { return nil }
            return "\(major).\(minor).\(micro)"
        },
        LibraryProbe(name: "fontconfig", files: ["libfontconfig.so.1", "libfontconfig.so"]) { handle in
            typealias Function = @convention(c) () -> Int32
            return symbol(handle, "FcGetVersion", as: Function.self).map { dotted(Int($0())) }
        },
        LibraryProbe(name: "FreeType", files: ["libfreetype.so.6", "libfreetype.so"]) { handle in
            typealias Initialize = @convention(c) (UnsafeMutablePointer<OpaquePointer?>) -> Int32
            typealias Done = @convention(c) (OpaquePointer?) -> Int32
            typealias Version = @convention(c) (OpaquePointer?, UnsafeMutablePointer<Int32>,
                                                 UnsafeMutablePointer<Int32>, UnsafeMutablePointer<Int32>) -> Void
            guard let initialize = symbol(handle, "FT_Init_FreeType", as: Initialize.self),
                  let done = symbol(handle, "FT_Done_FreeType", as: Done.self),
                  let version = symbol(handle, "FT_Library_Version", as: Version.self) else { return nil }
            var library: OpaquePointer?
            guard initialize(&library) == 0 else { return nil }
            defer { _ = done(library) }
            var major: Int32 = 0, minor: Int32 = 0, patch: Int32 = 0
            version(library, &major, &minor, &patch)
            return "\(major).\(minor).\(patch)"
        },
        LibraryProbe(name: "D-Bus (libdbus)", files: ["libdbus-1.so.3", "libdbus-1.so"]) { handle in
            typealias Function = @convention(c) (UnsafeMutablePointer<Int32>, UnsafeMutablePointer<Int32>,
                                                 UnsafeMutablePointer<Int32>) -> Void
            guard let function = symbol(handle, "dbus_get_version", as: Function.self) else { return nil }
            var major: Int32 = 0, minor: Int32 = 0, micro: Int32 = 0
            function(&major, &minor, &micro)
            return "\(major).\(minor).\(micro)"
        },
        LibraryProbe(name: "PAM", files: ["libpam.so.0", "libpam.so.6", "libpam.so"]) { _ in "installed" },
        LibraryProbe(name: "C library", files: ["libc.so.6", "libc.so.7", "libc.so"]) { handle in
            string(handle, "gnu_get_libc_version").map { "glibc " + $0 }
                ?? Sysctl.string("kern.osrelease").map { "FreeBSD libc " + $0 } ?? "installed"
        },
        LibraryProbe(name: "Swift runtime", files: ["libswiftCore.so"]) { _ in "Swift " + SystemInfo.swiftVersion },
    ]
}
