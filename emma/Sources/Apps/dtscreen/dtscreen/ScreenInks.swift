import CX11
import DtScreenCore

/// The colours of one screen.
struct ScreenInks {
    let black: UInt, white: UInt
    let ramp: [UInt]

    init(_ display: OpaquePointer, screen: Int32, saturation: Double, isMono: Bool) {
        black = XBlackPixel(display, screen)
        white = XWhitePixel(display, screen)
        var ramp: [UInt] = []
        if !isMono, XDisplayCells(display, screen) > 2 {
            for color in colorRamp(count: 64, saturation: saturation) {
                var cell = XColor()
                (cell.red, cell.green, cell.blue) = (UInt16(color.red) * 257, UInt16(color.green) * 257, UInt16(color.blue) * 257)
                guard XAllocColor(display, XDefaultColormap(display, screen), &cell) != 0 else { break }
                ramp.append(cell.pixel)
            }
        }
        self.ramp = ramp
    }
}
