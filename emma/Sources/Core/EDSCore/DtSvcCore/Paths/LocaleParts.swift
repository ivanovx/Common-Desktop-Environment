/// The parts of `$LANG` that %L, %l, %t and %c stand for.
public struct LocaleParts: Equatable, Sendable {
    public var full = "C", language = "C", territory = "", codeset = ""

    public init(_ lang: String?) {
        guard let lang, !lang.isEmpty else { return }
        full = lang
        var rest = Substring(lang)
        if let dot = rest.firstIndex(of: ".") {
            codeset = String(rest[rest.index(after: dot)...])
            rest = rest[..<dot]
        }
        if let underscore = rest.firstIndex(of: "_") {
            territory = String(rest[rest.index(after: underscore)...])
            rest = rest[..<underscore]
        }
        language = String(rest)
    }

    public func expand(_ path: String) -> String {
        var result = "", percent = false
        for c in path {
            if percent {
                percent = false
                switch c {
                case "L": result += full
                case "l": result += language
                case "t": result += territory
                case "c": result += codeset
                case "%": result += "%"
                default: result += "%\(c)"
                }
            } else if c == "%" {
                percent = true
            } else {
                result.append(c)
            }
        }
        return percent ? result + "%" : result
    }
}
