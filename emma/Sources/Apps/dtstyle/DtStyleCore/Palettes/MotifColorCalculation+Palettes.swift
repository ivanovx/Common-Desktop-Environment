import DtSvcCore
import Foundation

public extension MotifColorCalculation.RGB {
    /// `#RGB` with 1 to 4 digits for each colour.
    init?(hex text: String) {
        let digits = Array(text.dropFirst())
        guard text.hasPrefix("#"), [3, 6, 9, 12].contains(digits.count), digits.allSatisfy(\.isHexDigit) else { return nil }
        let count = digits.count / 3
        let parts = (0..<3).compactMap { UInt16(String(digits[$0 * count..<($0 + 1) * count]), radix: 16) }
        // As XParseColor does: the digits are the high bits.
        let shift = 16 - 4 * count
        self.init(red: parts[0] << shift, green: parts[1] << shift, blue: parts[2] << shift)
    }

    var hex: String { String(format: "#%04x%04x%04x", Int(red), Int(green), Int(blue)) }
}
