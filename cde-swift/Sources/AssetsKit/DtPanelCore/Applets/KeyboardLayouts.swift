import Foundation

/// A keyboard layout of XKB with an optional variant: "bg" + "phonetic".
public struct KeyboardLayout: Hashable, Sendable {
    public var layout: String
    public var variant: String

    public init(_ layout: String, variant: String = "") {
        self.layout = layout
        self.variant = variant
    }

    /// "bg" or "bg(phonetic)", as stored in the settings.
    public init?(code: String) {
        let code = code.trimmingCharacters(in: .whitespaces)
        guard !code.isEmpty else { return nil }
        if let open = code.firstIndex(of: "("), code.hasSuffix(")") {
            layout = String(code[..<open])
            variant = String(code[code.index(after: open)..<code.index(before: code.endIndex)])
        } else {
            layout = code
            variant = ""
        }
    }

    public var code: String { variant.isEmpty ? layout : "\(layout)(\(variant))" }

    /// What the panel shows: "US", "BG".
    public var shortLabel: String { String(layout.prefix(3)).uppercased() }
}

/// The XKB keyboard options that switch between the layouts.
public enum LayoutSwitchKey: String, CaseIterable, Sendable {
    case altShift = "grp:alt_shift_toggle"
    case ctrlShift = "grp:ctrl_shift_toggle"
    case winSpace = "grp:win_space_toggle"
    case altSpace = "grp:alt_space_toggle"
    case capsLock = "grp:caps_toggle"
    case rightAlt = "grp:toggle"
    case ctrlAlt = "grp:ctrl_alt_toggle"

    public var label: String {
        switch self {
        case .altShift: "Alt+Shift"
        case .ctrlShift: "Ctrl+Shift"
        case .winSpace: "Win+Space"
        case .altSpace: "Alt+Space"
        case .capsLock: "Caps Lock"
        case .rightAlt: "Right Alt"
        case .ctrlAlt: "Ctrl+Alt"
        }
    }
}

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

/// The keyboard setup of the server: `_XKB_RULES_NAMES` is
/// "rules\0model\0layout\0variant\0options".
public struct KeyboardSetup: Equatable, Sendable {
    public var layouts: [KeyboardLayout]
    public var options: [String]

    public init(layouts: [KeyboardLayout], options: [String]) {
        self.layouts = layouts
        self.options = options
    }

    public init(rulesNames: [String]) {
        func field(_ index: Int) -> [String] {
            guard rulesNames.indices.contains(index) else { return [] }
            return rulesNames[index].split(separator: ",", omittingEmptySubsequences: false).map(String.init)
        }
        let layouts = field(2), variants = field(3)
        self.layouts = layouts.enumerated().compactMap { index, layout in
            layout.isEmpty ? nil : KeyboardLayout(layout, variant: variants.indices.contains(index) ? variants[index] : "")
        }
        options = field(4).filter { !$0.isEmpty }
    }

    public var switchKey: LayoutSwitchKey? {
        options.lazy.compactMap { LayoutSwitchKey(rawValue: $0) }.first
    }

    /// `setxkbmap` arguments for these layouts and switch key; the other
    /// options (ctrl:nocaps, compose:...) are kept.
    public func setxkbmapArguments(switchKey: LayoutSwitchKey?) -> [String] {
        let kept = options.filter { !$0.hasPrefix("grp:") }
        let all = kept + (switchKey.map { [$0.rawValue] } ?? [])
        var arguments = ["setxkbmap", "-layout", layouts.map(\.layout).joined(separator: ","),
                         "-variant", layouts.map(\.variant).joined(separator: ","), "-option", ""]
        for option in all { arguments += ["-option", option] }
        return arguments
    }
}
