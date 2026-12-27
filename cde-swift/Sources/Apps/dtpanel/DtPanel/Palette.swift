import DtPanelCore
import MotifTheme

/// Споделена JDS / GNOME 2 палитра за панела и прозоречните рамки.
enum Palette {
    static let background = PixelColor(JDSTheme.panelMiddle)
    static let text = PixelColor(JDSTheme.panelText)
    static let clockFace = PixelColor(0xF2F2F2)
    static let busyIdle = PixelColor(0x3C9A50)
    static let busyActive = PixelColor(0xE0A020)
    static let mailAlert = PixelColor(0xD04040)
}
