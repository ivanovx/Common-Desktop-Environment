#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// How a locale writes numbers, money and dates, from the C library.
public struct LocaleFormats: Equatable, Sendable {
    /// "€"
    public private(set) var currencySymbol = ""
    /// "EUR"
    public private(set) var currencyCode = ""
    private var decimalPoint = ".", thousands = "", grouping: [Int] = []
    private var moneyPoint = ".", moneyThousands = "", moneyGrouping: [Int] = []
    private var moneyDigits = 2, symbolFirst = false, symbolSpace = true
    /// The example date in the format of the locale.
    public private(set) var date = "", time = ""

    /// Nil when the locale is not installed. `seconds` since 1970 are the
    /// example for `date` and `time`.
    public init?(locale name: String, seconds: Double = 0) {
        guard let locale = newlocale(LocaleMask.all, name, nil) else { return nil }
        defer { freelocale(locale) }
        // Of this thread only.
        let previous = uselocale(locale)
        defer { _ = uselocale(previous) }
        guard let format = localeconv()?.pointee else { return nil }
        func text(_ pointer: UnsafeMutablePointer<CChar>?) -> String { pointer.map { String(cString: $0) } ?? "" }
        /// Group sizes from the right; the last one repeats, CHAR_MAX ends them.
        func groups(_ pointer: UnsafeMutablePointer<CChar>?) -> [Int] {
            text(pointer).utf8.map(Int.init).prefix { $0 > 0 && $0 < 127 }.map { $0 }
        }
        decimalPoint = text(format.decimal_point)
        (thousands, grouping) = (text(format.thousands_sep), groups(format.grouping))
        currencySymbol = text(format.currency_symbol)
        currencyCode = String(text(format.int_curr_symbol).prefix(3))
        if case let point = text(format.mon_decimal_point), !point.isEmpty { moneyPoint = point }
        (moneyThousands, moneyGrouping) = (text(format.mon_thousands_sep), groups(format.mon_grouping))
        if (0...6).contains(Int(format.frac_digits)) { moneyDigits = Int(format.frac_digits) }
        symbolFirst = format.p_cs_precedes == 1
        symbolSpace = format.p_sep_by_space != 0
        date = Self.string(seconds, "%x", locale)
        time = Self.string(seconds, "%X", locale)
    }

    /// Whether the C library has the locale.
    public static func isInstalled(_ name: String) -> Bool {
        guard let locale = newlocale(LocaleMask.all, name, nil) else { return false }
        freelocale(locale)
        return true
    }

    public func number(_ value: Double, digits: Int = 2) -> String {
        Self.text(value, digits, decimalPoint, thousands, grouping)
    }

    /// The amount with the symbol of the currency.
    public func money(_ value: Double) -> String {
        let amount = Self.text(value, moneyDigits, moneyPoint, moneyThousands, moneyGrouping)
        guard !currencySymbol.isEmpty else { return amount }
        let space = symbolSpace ? "\u{A0}" : ""
        return symbolFirst ? currencySymbol + space + amount : amount + space + currencySymbol
    }

    static func text(_ value: Double, _ digits: Int, _ point: String, _ separator: String, _ groups: [Int]) -> String {
        var scale = 1
        for _ in 0..<digits { scale *= 10 }
        let units = Int((abs(value) * Double(scale)).rounded())
        var whole = String(units / scale)[...], parts: [Substring] = [], next = groups[...]
        while let size = next.first, !separator.isEmpty, whole.count > size {
            parts.insert(whole.suffix(size), at: 0)
            whole = whole.dropLast(size)
            if next.count > 1 { next.removeFirst() }
        }
        parts.insert(whole, at: 0)
        let fraction = String(units % scale)
        return (value < 0 && units > 0 ? "-" : "") + parts.joined(separator: separator)
            + (digits > 0 ? point + String(repeating: "0", count: digits - fraction.count) + fraction : "")
    }

    private static func string(_ seconds: Double, _ format: String, _ locale: locale_t) -> String {
        var parts = TimeText.localTime(seconds)
        return withUnsafeTemporaryAllocation(of: CChar.self, capacity: 256) { buffer in
            let length = strftime_l(buffer.baseAddress!, buffer.count, format, &parts, locale)
            return String(decoding: UnsafeRawBufferPointer(start: buffer.baseAddress, count: length), as: UTF8.self)
        }
    }
}
