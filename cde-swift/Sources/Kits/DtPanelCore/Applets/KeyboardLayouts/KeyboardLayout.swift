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
