import DtSvcCore

public enum ColorResources {
    /// What OK writes. Programs without dynamic colours read the last two.
    public static func text(_ palette: Palette, use: ColorUse, screen: Int, writesColors: Bool) -> String {
        var text = "*\(screen)*ColorPalette: \(palette.fileName)\n"
        guard writesColors else { return text }
        let background = palette.colors[use.primary]
        text += "*background: \(background.hex.uppercased())\n"
        text += "*foreground: \(MotifColorCalculation.derive(from: background).foreground.hex.uppercased())\n"
        return text
    }

    public static func text(_ use: ColorUse, screen: Int) -> String { "*\(screen)*ColorUse: \(use.rawValue)\n" }
}
