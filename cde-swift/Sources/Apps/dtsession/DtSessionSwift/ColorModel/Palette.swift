import CX11

final class Palette {
    static let suffix = ".dp"
    static let maxColors = 8

    let name: String
    var numberOfColors = 0
    var colors = [ColorSet](repeating: ColorSet(), count: maxColors)
    /// The pixel set string, built once (`converted`).
    var converted: [UInt8]?

    init(name: String) { self.name = name }

    /// "Default.dp" -> "Default".
    static func baseName(_ file: String) -> String {
        file.hasSuffix(suffix) ? String(file.dropLast(suffix.count)) : file
    }

    /// `SwitchAItoPS`: low colour uses entries 3 and 2 as 0 and 1.
    func switchActiveInactiveToPrimarySecondary() {
        colors[0] = colors[3]
        colors[1] = colors[2]
    }
}
