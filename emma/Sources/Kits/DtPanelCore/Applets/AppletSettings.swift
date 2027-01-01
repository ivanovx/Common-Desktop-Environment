import Foundation

/// The settings of the panel applets: `key = value` lines in
/// `~/.dt/panel-applets`, written back on every change.
public final class AppletSettings {
    public let path: String
    private var values: [String: String] = [:]
    /// Runs after every write: the owner tells the other programs.
    public var onSave: (() -> Void)?

    public static var defaultPath: String {
        let home = ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory()
        return home + "/.dt/panel-applets"
    }

    public init(path: String = AppletSettings.defaultPath) {
        self.path = path
        reload()
    }

    /// Reads the file again: another program changed it.
    public func reload() {
        values = (try? String(contentsOfFile: path, encoding: .utf8)).map(Self.parse) ?? [:]
    }

    public static func parse(_ text: String) -> [String: String] {
        var values: [String: String] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            let line = line.trimmingCharacters(in: .whitespaces)
            guard !line.hasPrefix("#"), let equals = line.firstIndex(of: "=") else { continue }
            let key = line[..<equals].trimmingCharacters(in: .whitespaces)
            guard !key.isEmpty else { continue }
            values[key] = line[line.index(after: equals)...].trimmingCharacters(in: .whitespaces)
        }
        return values
    }

    public var text: String {
        "# Panel applets (dtwm); the right mouse button on an applet or the Control Panel changes them.\n"
            + values.keys.sorted().map { "\($0) = \(values[$0]!)" }.joined(separator: "\n") + "\n"
    }

    public func string(_ key: String) -> String? { values[key] }

    public func string(_ key: String, default value: String) -> String { values[key] ?? value }

    public func bool(_ key: String, default value: Bool) -> Bool {
        values[key].map { ["true", "yes", "on", "1"].contains($0.lowercased()) } ?? value
    }

    public func list(_ key: String) -> [String]? {
        values[key].map { $0.split(separator: ",", omittingEmptySubsequences: false).map {
            $0.trimmingCharacters(in: .whitespaces)
        } }
    }

    public func set(_ key: String, _ value: String?) {
        guard values[key] != value else { return }
        values[key] = value
        save()
    }

    public func set(_ key: String, _ value: Bool) { set(key, value ? "true" : "false") }

    public func set(_ key: String, list: [String]) { set(key, list.joined(separator: ",")) }

    private func save() {
        let directory = (path as NSString).deletingLastPathComponent
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        try? text.write(toFile: path, atomically: true, encoding: .utf8)
        onSave?()
    }
}
