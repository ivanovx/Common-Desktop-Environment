import Foundation

public enum NumberBase: Int, CaseIterable, Sendable {
    case binary, octal, decimal, hexadecimal
    public var value: Int { [2, 8, 10, 16][rawValue] }
    /// As resources and session files have them.
    public var name: String { ["binary", "octal", "decimal", "hexadecimal"][rawValue] }
    public var label: String { ["Bin", "Oct", "Dec", "Hex"][rawValue] }
}

public enum Notation: Int, CaseIterable, Sendable {
    case engineering, fixed, scientific
    public var name: String { ["engineering", "fixed", "scientific"][rawValue] }
    public var label: String { ["Eng", "Fix", "Sci"][rawValue] }
}

/// Numbers as text: `make_number`, `make_fixed`, `make_eng_sci` and
/// `MPstr_to_num` of calctool.c.
public enum CalcFormat {
    public static let maximumDigits = 41
    private static let digits = Array("0123456789ABCDEF")
    /// Above these a fixed number does not fit in the display.
    private static let maximumFixed = [6.871947674e+10, 3.245185537e+32, 1e36, 2.230074520e+43]
    private static let minimumFactor = [0.5, 3, 1, 7]

    /// Nil when the number is too large for the display.
    /// - Parameter showsSmall: small numbers go to the scientific notation
    ///   instead of "0.00"; the lists of registers do not want that.
    public static func text(_ number: BigNumber, base: NumberBase, notation: Notation, accuracy: Int, showsSmall: Bool = true) -> String? {
        let size = abs(number.double)
        guard size.isFinite else { return nil }
        if notation != .fixed { return scientific(number, base: base, engineering: notation == .engineering, accuracy: accuracy) }
        let least = minimumFactor[base.rawValue] * pow(Double(base.value), -Double(accuracy + 1))
        if !number.isZero, size > maximumFixed[base.rawValue] || (showsSmall && size <= least * (1 + 1e-12)) {
            return scientific(number, base: base, engineering: false, accuracy: accuracy)
        }
        return fixed(number, base: base, accuracy: accuracy, limit: maximumDigits)
    }

    private static func half(_ base: BigNumber, _ accuracy: Int) -> BigNumber { .half / ((try? base.power(accuracy)) ?? .one) }

    static func fixed(_ number: BigNumber, base: NumberBase, accuracy: Int, limit: Int) -> String {
        let radix = BigNumber(base.value)
        let value = number.magnitude + half(radix, accuracy)
        var whole = value.truncated, part = value - whole, text: [Character] = []
        while !whole.isZero {
            let next = (whole / radix).truncated
            text.insert(digits[(whole - next * radix).integer ?? 0], at: 0)
            whole = next
        }
        if text.isEmpty { text = ["0"] }
        let room = min(accuracy, limit - 1 - text.count)
        if room > 0 {
            text.append(".")
            for _ in 0..<room {
                part = part * radix
                let digit = part.truncated
                text.append(digits[min(base.value - 1, digit.integer ?? 0)])
                part = part - digit
            }
        }
        return (number.sign < 0 ? "-" : "") + String(text)
    }

    static func scientific(_ number: BigNumber, base: NumberBase, engineering: Bool, accuracy: Int) -> String {
        let radix = BigNumber(base.value), step = engineering ? 3 : 1
        var mantissa = number.magnitude, exponent = 0
        func scaled(_ value: Int) -> BigNumber {
            let power = (try? radix.power(abs(value))) ?? .one
            return value < 0 ? number.magnitude * power : number.magnitude / power
        }
        if !mantissa.isZero {
            // The double tells the exponent, but for one at its border.
            let estimate = Int((log(max(mantissa.double, 1e-300)) / log(Double(base.value))).rounded(.down))
            exponent = Int((Double(estimate) / Double(step)).rounded(.down)) * step - step
            let limit = (try? radix.power(step)) ?? radix
            mantissa = scaled(exponent)
            // The rounding may make one digit more.
            while mantissa + half(radix, accuracy) >= limit {
                exponent += step
                mantissa = scaled(exponent)
            }
        }
        return (number.sign < 0 ? "-" : "") + fixed(mantissa, base: base, accuracy: accuracy, limit: maximumDigits - 6)
            + (exponent < 0 ? "e-" : "e+") + String(abs(exponent), radix: base.value, uppercase: true)
    }

    /// Every digit of the number, for files and for copying: the shortest
    /// decimal text that `parse` gives back.
    public static func exact(_ number: BigNumber) -> String {
        guard !number.isZero else { return "0" }
        let limbs = number.limbs.map { String(format: "%09d", Int($0)) }.joined()
        let leading = limbs.prefix { $0 == "0" }.count
        var digits = String(limbs.dropFirst(leading))
        while digits.last == "0" { digits.removeLast() }
        let exponent = number.exponent * 9 - leading - 1
        let sign = number.sign < 0 ? "-" : ""
        if exponent >= digits.count - 1, exponent < 30 { return sign + digits + String(repeating: "0", count: exponent - digits.count + 1) }
        if exponent >= 0, exponent < 30 { return sign + digits.prefix(exponent + 1) + "." + digits.dropFirst(exponent + 1) }
        if exponent < 0, exponent > -10 { return sign + "0." + String(repeating: "0", count: -exponent - 1) + digits }
        return sign + digits.prefix(1) + "." + (digits.count > 1 ? digits.dropFirst() : "0") + (exponent < 0 ? "e-" : "e+") + "\(abs(exponent))"
    }

    /// "12.5", "1.0 +3" (as the display has it while the exponent is
    /// typed), "1.25e-07". The exponent is in the same base. Nil when the
    /// text has no digits or something else in it.
    public static func parse(_ text: String, base: NumberBase) -> BigNumber? {
        var rest = text.drop { $0 == " " }, isNegative = false, hasDigits = false
        let radix = BigNumber(base.value)
        if let sign = rest.first, sign == "-" || sign == "+" {
            isNegative = sign == "-"
            rest.removeFirst()
        }
        /// In base 16 a small "e" before a sign is the exponent.
        func digit() -> Int? {
            guard let first = rest.first, first.isASCII, let digit = first.hexDigitValue, digit < base.value,
                  !(first == "e" && ["+", "-"].contains(rest.dropFirst().first)) else { return nil }
            rest.removeFirst()
            hasDigits = true
            return digit
        }
        var number = BigNumber.zero, places = 0, exponent = 0
        while let next = digit() { number = number * radix + BigNumber(next) }
        if rest.first == "." {
            rest.removeFirst()
            while let next = digit() {
                number = number * radix + BigNumber(next)
                places += 1
            }
        }
        guard hasDigits else { return nil }
        rest = rest.drop { $0 == " " }
        if rest.first == "e" || rest.first == "E" { rest.removeFirst() }
        if !rest.isEmpty {
            let isDown = rest.first == "-"
            if rest.first == "-" || rest.first == "+" { rest.removeFirst() }
            while exponent < 100_000, let next = digit() { exponent = exponent * base.value + next }
            if isDown { exponent.negate() }
            guard rest.allSatisfy({ $0 == " " }) else { return nil }
        }
        exponent -= places
        guard exponent != 0, !number.isZero else { return isNegative ? -number : number }
        guard let power = try? radix.power(abs(exponent)) else { return exponent < 0 ? .zero : nil }
        number = exponent < 0 ? number / power : number * power
        return isNegative ? -number : number
    }
}
