/// Order of names for people: letter case does not matter, and numbers go by
/// value ("file 9" before "file 10"). Without the collation tables of ICU.
public enum NameOrder {
    public static func precedes(_ a: String, _ b: String) -> Bool {
        let order = compare(a, b)
        return order == 0 ? a < b : order < 0
    }

    /// Negative, zero or positive, as strcmp.
    static func compare(_ a: String, _ b: String) -> Int {
        let left = Array(a.lowercased().unicodeScalars), right = Array(b.lowercased().unicodeScalars)
        var i = 0, j = 0
        while i < left.count, j < right.count {
            if isDigit(left[i]), isDigit(right[j]) {
                let x = number(left, &i), y = number(right, &j)
                // Without leading zeros the longer number is the greater one.
                if x.count != y.count { return x.count - y.count }
                for (p, q) in zip(x, y) where p != q { return p < q ? -1 : 1 }
            } else {
                if left[i] != right[j] { return left[i] < right[j] ? -1 : 1 }
                i += 1
                j += 1
            }
        }
        return (left.count - i) - (right.count - j)
    }

    private static func isDigit(_ scalar: Unicode.Scalar) -> Bool { ("0"..."9").contains(scalar) }

    private static func number(_ text: [Unicode.Scalar], _ index: inout Int) -> ArraySlice<Unicode.Scalar> {
        let start = index
        while index < text.count, isDigit(text[index]) { index += 1 }
        return text[start..<index].drop { $0 == "0" }
    }
}

extension StringProtocol {
    /// The same text but for the case of the letters.
    public func equalsIgnoringCase(_ other: some StringProtocol) -> Bool { lowercased() == other.lowercased() }

    public func containsIgnoringCase(_ other: some StringProtocol) -> Bool {
        let text = Array(lowercased().utf8), wanted = Array(other.lowercased().utf8)
        guard !wanted.isEmpty else { return true }
        guard text.count >= wanted.count else { return false }
        return (0...(text.count - wanted.count)).contains { text[$0..<($0 + wanted.count)].elementsEqual(wanted) }
    }
}
