import Foundation

/// A number with at least 55 significant decimal digits, in place of the MP
/// package of mp.c. Limbs have base 10^9, so decimal fractions are exact.
///
/// The value is ±0.l0 l1 l2 ... × base^exponent, and l0 is not zero.
public struct BigNumber: Sendable {
    static let count = 8
    private static let base: UInt64 = 1_000_000_000
    private static let zeros = [UInt32](repeating: 0, count: count)

    /// -1, 0 or 1.
    public private(set) var sign: Int
    private(set) var exponent: Int
    private(set) var limbs: [UInt32]

    public static let zero = BigNumber(sign: 0, exponent: 0, limbs: zeros)
    public static let one = BigNumber(1), half = BigNumber(sign: 1, exponent: 0, limbs: [500_000_000] + Array(zeros.dropFirst()))
    public static let pi = BigNumber(digits: "3.14159265358979323846264338327950288419716939937510582097494459230781640628620899")

    private init(sign: Int, exponent: Int, limbs: [UInt32]) { (self.sign, self.exponent, self.limbs) = (sign, exponent, limbs) }

    /// Limbs of any number; zeros in front go away, and those that do not
    /// fit are rounded.
    private init(sign: Int, exponent: Int, wide: [UInt32]) {
        guard let first = wide.firstIndex(where: { $0 != 0 }) else { self = .zero; return }
        var limbs = Array(wide[first...].prefix(Self.count)), exponent = exponent - first
        if first + Self.count < wide.count, UInt64(wide[first + Self.count]) * 2 >= Self.base {
            var index = Self.count - 1
            while index >= 0 {
                limbs[index] += 1
                if UInt64(limbs[index]) < Self.base { break }
                limbs[index] = 0
                index -= 1
            }
            if index < 0 {
                limbs = [1] + limbs.dropLast()
                exponent += 1
            }
        }
        limbs += Self.zeros.prefix(Self.count - limbs.count)
        (self.sign, self.exponent, self.limbs) = (sign, exponent, limbs)
    }

    public init(_ value: Int) {
        let size = value.magnitude
        self.init(sign: value.signum(), exponent: 3, wide: [
            UInt32(size / 1_000_000_000_000_000_000), UInt32(size / 1_000_000_000 % 1_000_000_000), UInt32(size % 1_000_000_000),
        ])
    }

    /// Nil for infinity and "not a number".
    public init?(_ value: Double) {
        guard value.isFinite else { return nil }
        guard value != 0 else { self = .zero; return }
        // Seventeen digits are what a double has.
        self.init(digits: String(format: "%.16e", value))
    }

    /// "-12.5e3", for constants and tests; wrong text is zero.
    public init(digits text: String) { self = CalcFormat.parse(text, base: .decimal) ?? .zero }

    public var double: Double {
        guard sign != 0 else { return 0 }
        // Beyond the range of a double the text would say inf or 0 too.
        guard abs(exponent) < 40 else { return exponent > 0 ? Double(sign) * .infinity : 0 }
        // The text rounds once, as strtod does; the limbs would round thrice.
        return Double(CalcFormat.exact(self)) ?? 0
    }

    public var isZero: Bool { sign == 0 }
    public var magnitude: BigNumber { BigNumber(sign: abs(sign), exponent: exponent, limbs: limbs) }
    public static prefix func - (a: BigNumber) -> BigNumber { BigNumber(sign: -a.sign, exponent: a.exponent, limbs: a.limbs) }

    // MARK: arithmetic

    private static func compareMagnitude(_ a: BigNumber, _ b: BigNumber) -> Int {
        if a.sign == 0 || b.sign == 0 { return abs(a.sign) - abs(b.sign) }
        if a.exponent != b.exponent { return a.exponent < b.exponent ? -1 : 1 }
        for (x, y) in zip(a.limbs, b.limbs) where x != y { return x < y ? -1 : 1 }
        return 0
    }

    public static func + (a: BigNumber, b: BigNumber) -> BigNumber {
        if a.sign == 0 { return b }
        if b.sign == 0 { return a }
        let order = compareMagnitude(a, b)
        if a.sign != b.sign, order == 0 { return .zero }
        let (large, small) = order >= 0 ? (a, b) : (b, a), shift = large.exponent - small.exponent
        guard shift <= count + 1 else { return large }
        // One limb in front for the carry and some behind for the rounding.
        let size = count + shift + 1
        var result = [Int64](repeating: 0, count: size)
        for index in 0..<count {
            result[index + 1] += Int64(large.limbs[index])
            result[index + 1 + shift] += Int64(small.limbs[index]) * (a.sign == b.sign ? 1 : -1)
        }
        var carry: Int64 = 0
        for index in stride(from: size - 1, through: 0, by: -1) {
            var value = result[index] + carry
            carry = 0
            if value < 0 { (value, carry) = (value + Int64(base), -1) } else if value >= Int64(base) { (value, carry) = (value - Int64(base), 1) }
            result[index] = value
        }
        return BigNumber(sign: large.sign, exponent: large.exponent + 1, wide: result.map { UInt32($0) })
    }

    public static func - (a: BigNumber, b: BigNumber) -> BigNumber { a + -b }

    public static func * (a: BigNumber, b: BigNumber) -> BigNumber {
        guard a.sign != 0, b.sign != 0 else { return .zero }
        var result = [UInt64](repeating: 0, count: 2 * count)
        for i in stride(from: count - 1, through: 0, by: -1) where a.limbs[i] != 0 {
            var carry: UInt64 = 0
            for j in stride(from: count - 1, through: 0, by: -1) {
                let value = UInt64(a.limbs[i]) * UInt64(b.limbs[j]) + result[i + j + 1] + carry
                result[i + j + 1] = value % base
                carry = value / base
            }
            result[i] += carry
        }
        return BigNumber(sign: a.sign * b.sign, exponent: a.exponent + b.exponent, wide: result.map { UInt32($0) })
    }

    /// The divisor must not be zero.
    public static func / (a: BigNumber, b: BigNumber) -> BigNumber {
        precondition(b.sign != 0)
        guard a.sign != 0 else { return .zero }
        // Long division (Knuth's algorithm D) on integers of base 10^9.
        let scale = base / (UInt64(b.limbs[0]) + 1), n = count, m = count + 2
        func scaled(_ limbs: [UInt32], zeros: Int) -> [UInt64] {
            var result = limbs.map { UInt64($0) } + [UInt64](repeating: 0, count: zeros), carry: UInt64 = 0
            for index in result.indices.reversed() {
                let value = result[index] * scale + carry
                result[index] = value % base
                carry = value / base
            }
            return [carry] + result
        }
        var u = scaled(a.limbs, zeros: m)
        let v = Array(scaled(b.limbs, zeros: 0).dropFirst())
        var quotient: [UInt32] = []
        for j in 0...m {
            let top = u[j] * base + u[j + 1]
            var guess = min(top / v[0], base - 1), rest = top - guess * v[0]
            while rest < base, guess * v[1] > rest * base + u[j + 2] {
                guess -= 1
                rest += v[0]
            }
            var borrow: Int64 = 0, carry: UInt64 = 0
            for i in stride(from: n - 1, through: 0, by: -1) {
                let product = guess * v[i] + carry
                carry = product / base
                var value = Int64(u[j + i + 1]) - Int64(product % base) + borrow
                borrow = 0
                if value < 0 { (value, borrow) = (value + Int64(base), -1) }
                u[j + i + 1] = UInt64(value)
            }
            var head = Int64(u[j]) - Int64(carry) + borrow
            if head < 0 {
                guess -= 1
                carry = 0
                for i in stride(from: n - 1, through: 0, by: -1) {
                    let sum = u[j + i + 1] + v[i] + carry
                    u[j + i + 1] = sum % base
                    carry = sum / base
                }
                head += Int64(carry)
            }
            u[j] = UInt64(head)
            quotient.append(UInt32(guess))
        }
        return BigNumber(sign: a.sign * b.sign, exponent: a.exponent - b.exponent + 1, wide: quotient)
    }

    /// Without the digits after the point.
    public var truncated: BigNumber {
        guard sign != 0, exponent > 0 else { return .zero }
        guard exponent < Self.count else { return self }
        return BigNumber(sign: sign, exponent: exponent, limbs: Array(limbs.prefix(exponent)) + Array(Self.zeros.dropFirst(exponent)))
    }

    public var fraction: BigNumber { self - truncated }
    public var isInteger: Bool { fraction.isZero }
    /// Nil when it does not fit, or has a fraction.
    public var integer: Int? {
        guard isInteger, magnitude < BigNumber(1_000_000_000_000_000_000) else { return nil }
        return sign * limbs.prefix(max(0, exponent)).reduce(0) { $0 * Int(Self.base) + Int($1) }
    }
}

extension BigNumber: Comparable {
    public static func == (a: BigNumber, b: BigNumber) -> Bool { a.sign == b.sign && compareMagnitude(a, b) == 0 }
    public static func < (a: BigNumber, b: BigNumber) -> Bool {
        a.sign != b.sign ? a.sign < b.sign : a.sign * compareMagnitude(a, b) < 0
    }
}

/// What the display shows instead of a result.
public struct CalcError: Error, Equatable, Sendable {
    public var text: String
    public init(_ text: String = "Error") { self.text = text }
}

// MARK: functions

extension BigNumber {
    /// Smaller results of functions are rounding errors.
    private static let noise = BigNumber(digits: "1e-55")
    private static let two = BigNumber(2), ln10 = logarithmOfTen()

    private static func logarithmOfTen() -> BigNumber {
        // ln 10 = 2 * atanh(9/11)
        let x = BigNumber(9) / BigNumber(11), square = x * x
        var power = x, sum = x, n = 3
        while !power.isZero, power.exponent > sum.exponent - count - 1 {
            power = power * square
            sum = sum + power / BigNumber(n)
            n += 2
        }
        return sum * BigNumber(2)
    }

    /// Anything that a double cannot hold is too large for the display.
    func checked() throws -> BigNumber {
        guard double.isFinite else { throw CalcError() }
        return self
    }

    public static func divide(_ a: BigNumber, _ b: BigNumber) throws -> BigNumber {
        guard !b.isZero else { throw CalcError() }
        return a / b
    }

    public func squareRoot() throws -> BigNumber {
        guard sign >= 0 else { throw CalcError() }
        guard sign > 0 else { return self }
        // The limbs with the exponent 0 or 1 are a double for sure.
        let odd = exponent & 1, small = BigNumber(sign: 1, exponent: odd, limbs: limbs)
        var root = BigNumber(small.double.squareRoot())!
        for _ in 0..<3 { root = (root + small / root) * .half }
        root.exponent += (exponent - odd) / 2
        return root
    }

    public func power(_ n: Int) throws -> BigNumber {
        guard n >= 0 else { return try Self.divide(.one, power(-n)) }
        var result = BigNumber.one, square = self, n = n
        while n > 0 {
            if n & 1 == 1 { result = try (result * square).checked() }
            n >>= 1
            if n > 0 {
                square = square * square
                // Too large for ever, or zero for ever.
                if square.exponent > 1000 { throw CalcError() }
                if square.exponent < -1000 { return .zero }
            }
        }
        return result
    }

    /// `mppwr2`.
    public func power(_ other: BigNumber) throws -> BigNumber {
        if let n = other.integer, abs(n) < 1 << 40 { return try power(n) }
        guard sign > 0 else {
            guard sign == 0, other.sign > 0 else { throw CalcError() }
            return .zero
        }
        return try (logarithm() * other).exponential()
    }

    public func exponential() throws -> BigNumber {
        guard magnitude < BigNumber(2000) else {
            guard sign < 0 else { throw CalcError() }
            return .zero
        }
        // e^x = (e^(x/1024))^1024
        let x = self / BigNumber(1024)
        var term = BigNumber.one, sum = BigNumber.one, n = 1
        while !term.isZero, term.exponent > -Self.count - 1 {
            term = term * x / BigNumber(n)
            sum = sum + term
            n += 1
        }
        for _ in 0..<10 { sum = sum * sum }
        return try sum.checked()
    }

    public func logarithm() throws -> BigNumber {
        guard sign > 0 else { throw CalcError() }
        // x = m * 10^(9e), and m has a logarithm near that of a double.
        let m = BigNumber(sign: 1, exponent: 1, limbs: limbs)
        var y = BigNumber(Foundation.log(m.double))!
        // Halley: the number of right digits is three times as large.
        for _ in 0..<2 {
            let e = try y.exponential()
            y = y + Self.two * (m - e) / (m + e)
        }
        return y + Self.ln10 * BigNumber(9 * (exponent - 1))
    }

    public func decimalLogarithm() throws -> BigNumber {
        // Powers of ten are exact.
        let result = try logarithm() / Self.ln10, near = (result + (result.sign < 0 ? -BigNumber.half : .half)).truncated
        return (result - near).magnitude < Self.noise ? near : result
    }

    /// Sine and cosine of an angle in radians.
    private func circular() -> (sine: BigNumber, cosine: BigNumber) {
        let turn = Self.pi * Self.two
        var x = self - (self / turn).truncated * turn
        x = x / BigNumber(8)
        let square = -(x * x)
        var sine = x, cosine = BigNumber.one, term = x, other = BigNumber.one, n = 1
        while !other.isZero, other.exponent > -Self.count - 1 {
            other = other * square / BigNumber(n * (n + 1))
            cosine = cosine + other
            term = term * square / BigNumber((n + 1) * (n + 2))
            sine = sine + term
            n += 2
        }
        for _ in 0..<3 { (sine, cosine) = (Self.two * sine * cosine, cosine * cosine - sine * sine) }
        return (sine, cosine)
    }

    private var withoutNoise: BigNumber { magnitude < Self.noise ? .zero : self }

    public func sine() -> BigNumber { circular().sine.withoutNoise }
    public func cosine() -> BigNumber { circular().cosine.withoutNoise }
    public func tangent() throws -> BigNumber {
        let (sine, cosine) = circular()
        return try Self.divide(sine, cosine.withoutNoise).withoutNoise
    }

    public func arcTangent() -> BigNumber {
        guard !isZero else { return self }
        // atan x = pi/2 - atan 1/x keeps the double good for large values.
        if magnitude > .one {
            let rest = (.one / self).arcTangent(), quarter = Self.pi * .half
            return (sign > 0 ? quarter : -quarter) - rest
        }
        var y = BigNumber(atan(double))!
        for _ in 0..<2 {
            let (sine, cosine) = y.circular()
            // tan d = (x cos y - sin y) / (cos y + x sin y), and d is small.
            let d = (self * cosine - sine) / (cosine + self * sine)
            y = y + d - d * d * d / BigNumber(3)
        }
        return y
    }

    public func arcCosine() throws -> BigNumber {
        guard magnitude <= .one else { throw CalcError("acos DOMAIN error") }
        if isZero { return Self.pi * .half }
        if self == .one { return .zero }
        if self == -.one { return Self.pi }
        let angle = try ((.one - self * self).squareRoot() / self).arcTangent()
        return sign > 0 ? angle : angle + Self.pi
    }

    public func arcSine() throws -> BigNumber {
        guard magnitude <= .one else { throw CalcError("asin DOMAIN error") }
        return try (Self.pi * .half - arcCosine()).withoutNoise
    }

    public func hyperbolicSine() throws -> BigNumber {
        // The difference loses digits near zero; the series does not.
        if magnitude < BigNumber(digits: "0.01") {
            var term = self, sum = self, n = 2
            while !term.isZero, term.exponent > sum.exponent - Self.count - 1 {
                term = term * self * self / BigNumber(n * (n + 1))
                sum = sum + term
                n += 2
            }
            return sum
        }
        return try (exponential() - (-self).exponential()) * .half
    }
    public func hyperbolicCosine() throws -> BigNumber { try (magnitude.exponential() + (-magnitude).exponential()) * .half }
    public func hyperbolicTangent() throws -> BigNumber {
        if magnitude > BigNumber(100) { return sign > 0 ? .one : -.one }
        return try hyperbolicSine() / hyperbolicCosine()
    }

    public func inverseHyperbolicCosine() throws -> BigNumber {
        guard self >= .one else { throw CalcError("acosh DOMAIN error") }
        return try (self + (self * self - .one).squareRoot()).logarithm()
    }
    public func inverseHyperbolicSine() throws -> BigNumber {
        let result = try (magnitude + (self * self + .one).squareRoot()).logarithm()
        return sign < 0 ? -result : result
    }
    public func inverseHyperbolicTangent() throws -> BigNumber {
        guard magnitude < .one else { throw CalcError("atanh DOMAIN error") }
        return try ((.one + self) / (.one - self)).logarithm() * .half
    }

    /// Whole numbers from zero only.
    public func factorial() throws -> BigNumber {
        guard let n = integer, n >= 0, n < 1000 else { throw CalcError() }
        var result = BigNumber.one
        for factor in stride(from: 2, through: n, by: 1) { result = try (result * BigNumber(factor)).checked() }
        return result
    }
}
