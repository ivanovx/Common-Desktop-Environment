import Foundation

/// `ARG_COUNT`: `*`, `n`, `<n` or `>n`.
public enum ArgumentCount: Equatable, Sendable {
    case any, exactly(Int), fewer(Int), more(Int)

    init?(_ text: String) {
        if text == "*" { self = .any; return }
        let sign = text.first.flatMap { "<>".contains($0) ? $0 : nil }
        guard let n = Int(String(sign == nil ? text[...] : text.dropFirst()).trimmedBlanks), n >= 0 else { return nil }
        switch sign {
        case "<": self = .fewer(n)
        case ">": self = .more(n)
        default: self = .exactly(n)
        }
    }

    func accepts(_ count: Int) -> Bool {
        switch self {
        case .any: true
        case .exactly(let n): count == n
        case .fewer(let n): count < n
        case .more(let n): count > n
        }
    }

    var specificity: Int {
        switch self {
        case .exactly: 4
        case .fewer: 3
        case .more: 2
        case .any: 1
        }
    }
}
