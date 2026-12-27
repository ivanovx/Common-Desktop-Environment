import DtStyleCore
import MotifControls
import MotifTheme

extension RGBColor {
    init(_ color: RGB) { self.init(red: Double(color.red) / 65535, green: Double(color.green) / 65535, blue: Double(color.blue) / 65535) }
}
