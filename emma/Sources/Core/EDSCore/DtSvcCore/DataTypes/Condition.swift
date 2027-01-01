import Foundation

/// Terms joined by `&` and `|`, each of which `!` can negate. Read from left
/// to right and left as soon as the answer is known, as DtSvc does it.
struct Condition<Operand: Equatable & Sendable>: Equatable, Sendable {
    struct Term: Equatable, Sendable {
        var negated: Bool
        var operand: Operand
        /// The sign after the term; nil after the last one.
        var join: Character?
    }
    var terms: [Term]

    init(_ text: String, separators: (String) -> [String.Index] = Condition.allSeparators,
         _ operand: (String) -> Operand) {
        terms = []
        var start = text.startIndex
        for end in separators(text) + [text.endIndex] {
            var part = String(text[start..<end]).trimmedBlanks
            let negated = part.hasPrefix("!") && part.count > 1
            if negated { part = String(part.dropFirst()).trimmedBlanks }
            let join = end < text.endIndex ? text[end] : nil
            terms.append(Term(negated: negated, operand: operand(part), join: join))
            if end < text.endIndex { start = text.index(after: end) }
        }
    }

    static func allSeparators(_ text: String) -> [String.Index] { text.indices.filter { text[$0] == "&" || text[$0] == "|" } }

    func evaluate(_ test: (Operand) -> Bool) -> Bool {
        var result = false
        for term in terms {
            result = test(term.operand) != term.negated
            if (term.join == "&") != result { break }
        }
        return result
    }

    /// The only term, when it is a plain one.
    var single: Operand? { terms.count == 1 && !terms[0].negated ? terms[0].operand : nil }
}
