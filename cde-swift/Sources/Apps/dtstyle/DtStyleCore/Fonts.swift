// The font sizes of the Font dialog and the resources that a choice writes
// (Font.c).

import Foundation

/// A system font and a user font that belong together.
public struct FontChoice: Equatable, Sendable {
    /// XLFD names or patterns, as Motif font lists.
    public var system: String, user: String

    public init(system: String, user: String) { (self.system, self.user) = (system, user) }

    /// The names of the standard interface fonts in Dtstyle's app-defaults,
    /// and their height in pixels.
    private static let sizes = [("xxs", 10), ("xs", 12), ("s", 14), ("m", 17), ("l", 18), ("xl", 20), ("xxl", 24)]
    /// Where the session starts when no font is set (sys.font).
    public static let defaultIndex = 3

    public static let standard = sizes.map { size, _ in
        FontChoice(system: "-dt-interface system-medium-r-normal-\(size)*-*-*-*-*-*-*-*-*:",
                   user: "-dt-interface user-medium-r-normal-\(size)*-*-*-*-*-*-*-*-*:")
    }

    /// The resources numFonts, systemFont1…, userFont1…, where a missing one
    /// keeps its default.
    public static func choices(_ resource: (String) -> String?) -> [FontChoice] {
        let count = min(resource("numFonts").flatMap { Int($0.trimmingCharacters(in: .whitespaces)) } ?? standard.count, 20)
        return (0..<max(1, count)).compactMap { index in
            let known = standard.indices.contains(index) ? standard[index] : nil
            guard let system = resource("systemFont\(index + 1)") ?? known?.system,
                  let user = resource("userFont\(index + 1)") ?? known?.user else { return nil }
            return FontChoice(system: system, user: user)
        }
    }

    /// Which of the choices the session uses now.
    public static func index(in choices: [FontChoice], systemFont: String?, userFont: String?) -> Int? {
        func clean(_ text: String) -> String { text.trimmingCharacters(in: .whitespaces) }
        return choices.firstIndex { clean($0.system) == systemFont.map(clean) && clean($0.user) == userFont.map(clean) }
    }

    /// Height in pixels, as far as the name says it.
    public var pixelSize: Int? {
        let fields = system.split(separator: "-", omittingEmptySubsequences: false).map(String.init)
        // "-dt-interface system-medium-r-normal-m*-…" has no field for the width.
        if fields.count > 6, let size = Self.sizes.first(where: { $0.0 + "*" == fields[6] })?.1 { return size }
        return fields.count > 7 ? Int(fields[7]) : nil
    }

    // MARK: resources

    /// The resources as Motif, Xt and the desktop read them.
    public var resources: String {
        let system = [ "*systemFont", "*FontList", "*buttonFontList", "*labelFontList"]
        let user = ["*userFont", "*textFontList", "*XmText*FontList", "*XmTextField*FontList", "*DtEditor*textFontList"]
        return system.map { "\($0): \(self.system)\n" }.joined() + user.map { "\($0): \(self.user)\n" }.joined()
            + "*Font: \(Self.firstFont(self.user))\n*FontSet: \(Self.fontSet(self.user))\n"
    }

    /// The first font of a font list, for programs that take only one.
    static func firstFont(_ list: String) -> String { String(list.prefix { !",:=".contains($0) }) }

    /// A font list as the base names of a font set. The character set is left
    /// open, for the font set finds those of the language.
    static func fontSet(_ list: String) -> String {
        list.prefix { !":=".contains($0) }.split(whereSeparator: { $0 == ";" || $0 == "," }).map { name in
            var dashes = 0
            guard let last = name.firstIndex(where: { if $0 == "-" { dashes += 1 }; return dashes == 13 }) else { return String(name) }
            return name[...last] + "*-*"
        }.joined(separator: ",")
    }
}
