import Foundation

/// The formats and the currency the user chose in the Control Panel, in
/// `~/.dt/locale`. dtsession sets them before it starts anything; what is not
/// chosen stays as the login gave it.
public struct SessionLocale: Equatable, Sendable {
    /// Dates, numbers, measures and paper: a locale, such as "bg_BG.UTF-8".
    public var formats: String?
    public var currency: String?

    public init(formats: String? = nil, currency: String? = nil) {
        (self.formats, self.currency) = (formats, currency)
    }

    public static func defaultPath(home: String) -> String { home + "/.dt/locale" }

    public static func load(from path: String) -> SessionLocale {
        FileManager.default.contents(atPath: path).map { SessionLocale(text: String(decoding: $0, as: UTF8.self)) } ?? SessionLocale()
    }

    public init(text: String) {
        for line in text.split(whereSeparator: \.isNewline) where !line.hasPrefix("#") {
            let parts = line.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2, Self.isName(parts[1]) else { continue }
            switch parts[0] {
            case "formats": formats = parts[1]
            case "currency": currency = parts[1]
            default: break
            }
        }
    }

    public var text: String {
        "# The formats of the session (dtsession); the Control Panel changes them.\n"
            + [("formats", formats), ("currency", currency)]
            .compactMap { name, value in value.map { "\(name) = \($0)\n" } }.joined()
    }

    public func save(to path: String) throws {
        try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent,
                                                withIntermediateDirectories: true)
        try text.write(toFile: path, atomically: true, encoding: .utf8)
    }

    private static func isName(_ name: String) -> Bool {
        !name.isEmpty && name.utf8.allSatisfy {
            UInt8(ascii: "a")...UInt8(ascii: "z") ~= $0 || UInt8(ascii: "A")...UInt8(ascii: "Z") ~= $0
                || UInt8(ascii: "0")...UInt8(ascii: "9") ~= $0 || "_.@-".utf8.contains($0)
        }
    }

    private static let formatVariables = ["LC_TIME", "LC_NUMERIC", "LC_MEASUREMENT", "LC_PAPER"]

    /// What changes in `environment`; nil removes a variable. A locale that is
    /// not installed (any more) is left out.
    public func changes(to environment: [String: String], isInstalled: (String) -> Bool) -> [String: String?] {
        let formats = formats.flatMap { isInstalled($0) ? $0 : nil }
        let currency = currency.flatMap { isInstalled($0) ? $0 : nil }
        guard formats != nil || currency != nil else { return [:] }
        var changes: [String: String?] = [:]
        // LC_ALL would hide the others: what it said becomes LANG.
        if let all = environment["LC_ALL"], !all.isEmpty {
            changes["LC_ALL"] = .some(nil)
            changes["LANG"] = all
        }
        if let formats { for name in Self.formatVariables { changes[name] = formats } }
        if let currency = currency ?? formats { changes["LC_MONETARY"] = currency }
        return changes
    }
}
