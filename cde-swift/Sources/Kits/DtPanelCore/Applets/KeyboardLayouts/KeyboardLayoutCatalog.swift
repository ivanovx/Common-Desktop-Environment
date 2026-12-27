import Foundation

/// The layouts XKB knows, from `rules/evdev.lst`, and the keyboard setup
/// the X server has (`_XKB_RULES_NAMES`).
public struct KeyboardLayoutCatalog: Sendable {
    public struct Entry: Sendable {
        public var layout: String
        public var name: String
        /// (variant, name)
        public var variants: [(String, String)]
    }

    public private(set) var entries: [Entry] = []
    private var names: [String: String] = [:]

    public static let ruleFiles = ["/usr/share/X11/xkb/rules/evdev.lst", "/usr/local/share/X11/xkb/rules/evdev.lst",
                                   "/usr/X11R6/share/X11/xkb/rules/evdev.lst"]

    public init(text: String) {
        var section = ""
        var byLayout: [String: Entry] = [:]
        var order: [String] = []
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = String(raw)
            if line.hasPrefix("!") {
                section = line.dropFirst().trimmingCharacters(in: .whitespaces)
                continue
            }
            let words = line.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
            guard words.count == 2 else { continue }
            let key = String(words[0])
            let rest = words[1].trimmingCharacters(in: .whitespaces)
            switch section {
            case "layout":
                byLayout[key] = Entry(layout: key, name: rest, variants: [])
                order.append(key)
            case "variant":
                // "phonetic        bg: Bulgarian (traditional phonetic)"
                guard let colon = rest.firstIndex(of: ":") else { continue }
                let layout = String(rest[..<colon])
                let name = rest[rest.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                byLayout[layout]?.variants.append((key, name))
            default:
                continue
            }
        }
        entries = order.compactMap { byLayout[$0] }.sorted { $0.name < $1.name }
        for entry in entries {
            names[entry.layout] = entry.name
            for (variant, name) in entry.variants { names["\(entry.layout)(\(variant))"] = name }
        }
    }

    public init() {
        let text = Self.ruleFiles.lazy.compactMap { try? String(contentsOfFile: $0, encoding: .utf8) }.first
        self.init(text: text ?? "")
    }

    /// "Bulgarian (traditional phonetic)"; the code when XKB has no name.
    public func name(of layout: KeyboardLayout) -> String {
        names[layout.code] ?? names[layout.layout].map { layout.variant.isEmpty ? $0 : "\($0) (\(layout.variant))" }
            ?? layout.code
    }
}
