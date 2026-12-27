import DtSvcCore

/// A colour as the editor shows it: hue 0-359, the others 0-1.
public struct HSV: Equatable, Sendable {
    public var hue: Double, saturation: Double, value: Double

    public init(hue: Double, saturation: Double, value: Double) {
        (self.hue, self.saturation, self.value) = (hue, saturation, value)
    }

    public init(_ color: RGB) {
        let r = Double(color.red) / 65535, g = Double(color.green) / 65535, b = Double(color.blue) / 65535
        let top = max(r, g, b), spread = top - min(r, g, b)
        value = top
        saturation = top > 0 ? spread / top : 0
        guard spread > 0 else { hue = 0; return }
        let sixth = top == r ? (g - b) / spread : top == g ? 2 + (b - r) / spread : 4 + (r - g) / spread
        hue = (sixth < 0 ? sixth + 6 : sixth) * 60
    }

    public var rgb: RGB {
        func channel(_ offset: Double) -> UInt16 {
            let k = (offset + hue / 60).truncatingRemainder(dividingBy: 6)
            return UInt16(((value - value * saturation * max(0, min(k, 4 - k, 1))) * 65535).rounded())
        }
        return RGB(red: channel(5), green: channel(3), blue: channel(1))
    }
}
