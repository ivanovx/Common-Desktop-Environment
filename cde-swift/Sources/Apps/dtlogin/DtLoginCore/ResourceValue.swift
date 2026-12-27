#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

// MARK: преобразуване на стойности (GetResource)

enum ResourceValue {
    /// Празен низ значи "няма" (в C показалецът остава NULL).
    static func string(_ s: String) -> String? { s.isEmpty ? nil : s }

    /// atoi() над първите 49 знака.
    static func int(_ s: String) -> Int { cInt(String(s.prefix(49))) }

    /// true/on/yes и false/off/no; всичко друго оставя предишната стойност.
    static func bool(_ s: String, previous: Bool) -> Bool {
        switch String(s.prefix(49)).lowercased() {
        case "true", "on", "yes": return true
        case "false", "off", "no": return false
        default: return previous
        }
    }

    static func argv(_ s: String) -> [String] { ProcessEnvironment.words(s) }

    static func cInt(_ s: String) -> Int {
        var chars = s.drop(while: { $0 == " " || $0 == "\t" || $0 == "\n" })
        var negative = false
        if let f = chars.first, f == "-" || f == "+" {
            negative = f == "-"
            chars = chars.dropFirst()
        }
        var value = 0
        for ch in chars {
            guard let d = ch.wholeNumberValue, ch.isASCII else { break }
            let (m, o1) = value.multipliedReportingOverflow(by: 10)
            let (a, o2) = m.addingReportingOverflow(d)
            if o1 || o2 { return negative ? Int(Int32.min) : Int(Int32.max) }
            value = a
        }
        return negative ? -value : value
    }
}

/// CleanUpName: ':' и '.' стават '_'; най-много maxLength-1 знака.
public func cleanUpName(_ src: String, maxLength: Int) -> String {
    var out = ""
    var remaining = maxLength
    for ch in src {
        remaining -= 1
        if remaining <= 0 { break }
        out.append(ch == ":" || ch == "." ? "_" : ch)
    }
    return out
}
