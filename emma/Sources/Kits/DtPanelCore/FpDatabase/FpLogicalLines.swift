/// The lines of an EDS database file with `\` continuations joined.
///
/// Works on the bytes: the desktop reads all these files when it starts, and
/// almost every line can be used in place, without a copy.
struct FpLogicalLines {
    typealias Bytes = Slice<UnsafeBufferPointer<UInt8>>

    private let text: UnsafeBufferPointer<UInt8>

    init(_ text: UnsafeBufferPointer<UInt8>) { self.text = text }

    /// Calls `body` with the number of the first physical line and the text
    /// without blanks around it. The bytes are valid only during the call.
    func forEach(_ body: (Int, Bytes) -> Void) {
        var joined: [UInt8] = []
        var joinedStart = 0
        var number = 0
        var start = text.startIndex
        while start <= text.endIndex {
            number += 1
            let end = text[start...].firstIndex { $0 == .lineFeed || $0 == .carriageReturn } ?? text.endIndex
            var line = text[start..<end]
            line.trimEnd()
            if line.last == .backslash {
                // The blanks before the backslash stay, those of the next line go.
                line.removeLast()
                if joined.isEmpty { joinedStart = number } else { line.trimStart() }
                joined += line
            } else if joined.isEmpty {
                line.trimStart()
                body(number, line)
            } else {
                line.trimStart()
                joined += line
                Self.pass(joined, from: joinedStart, to: body)
                joined.removeAll(keepingCapacity: true)
            }
            let isPair = end + 1 < text.endIndex && text[end] == .carriageReturn && text[end + 1] == .lineFeed
            start = end + (isPair ? 2 : 1)
        }
        if !joined.isEmpty { Self.pass(joined, from: joinedStart, to: body) }
    }

    private static func pass(_ joined: [UInt8], from number: Int, to body: (Int, Bytes) -> Void) {
        joined.withUnsafeBufferPointer { buffer in
            var line = buffer[...]
            line.trimEnd()
            line.trimStart()
            body(number, line)
        }
    }
}

extension UInt8 {
    static let lineFeed = UInt8(ascii: "\n")
    static let carriageReturn = UInt8(ascii: "\r")
    static let backslash = UInt8(ascii: "\\")
    var isBlank: Bool { self == UInt8(ascii: " ") || self == UInt8(ascii: "\t") }
}

extension Slice<UnsafeBufferPointer<UInt8>> {
    mutating func trimStart() { while let byte = first, byte.isBlank { removeFirst() } }
    mutating func trimEnd() { while let byte = last, byte.isBlank { removeLast() } }

    /// The first word and what follows it.
    var firstWordAndRest: (word: Self, rest: Self) {
        let end = firstIndex(where: \.isBlank) ?? endIndex
        var rest = self[end...]
        rest.trimStart()
        return (self[..<end], rest)
    }

    var string: String { String(decoding: self, as: UTF8.self) }
}
