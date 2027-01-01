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
