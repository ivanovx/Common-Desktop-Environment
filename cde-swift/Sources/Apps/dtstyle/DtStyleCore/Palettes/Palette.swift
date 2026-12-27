import DtSvcCore
import Foundation

/// The eight background colours of a desktop.
public struct Palette: Equatable, Sendable {
    public static let colorCount = 8
    /// For a line that is missing or is no colour.
    public static let fallback = RGB(red: 0x7200, green: 0x9f00, blue: 0xff00)
    static let maximumFileSize = 1024

    /// The file name without ".dp".
    public var name: String
    public var colors: [RGB]

    public init(name: String, colors: [RGB]) {
        self.name = name
        self.colors = Array((colors + Array(repeating: Self.fallback, count: Self.colorCount)).prefix(Self.colorCount))
    }

    /// Nil when the text has nothing of a palette.
    public init?(name: String, text: String) {
        let lines = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        let colors = lines.prefix(Self.colorCount).map { RGB(hex: $0) }
        guard colors.contains(where: { $0 != nil }) else { return nil }
        self.init(name: name, colors: colors.map { $0 ?? Self.fallback })
    }

    public var fileName: String { name + ".dp" }
    public var text: String { colors.map { $0.hex + "\n" }.joined() }
}
