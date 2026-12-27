extension String {
    /// A backslash at the end that is not itself escaped.
    var endsWithContinuation: Bool {
        utf8.last == UInt8(ascii: "\\") && utf8.reversed().prefix { $0 == UInt8(ascii: "\\") }.count % 2 == 1
    }

    var trimmedBlanks: String {
        guard let first = firstIndex(where: { !$0.isBlank }), let last = lastIndex(where: { !$0.isBlank }) else { return "" }
        return String(self[first...last])
    }

    /// The first word and the rest, without the blanks around it.
    var keywordAndValue: (String, String) {
        let end = firstIndex(where: \.isBlank) ?? endIndex
        return (String(self[..<end]), String(self[end...]).trimmedBlanks)
    }
}
