import Foundation

/// `CONTENT offset type data`.
struct ContentTest: Equatable, Sendable {
    enum Data: Equatable, Sendable { case bytes([UInt8]), fileName(String), never }
    var offset: Int
    var kind: String
    var data: Data

    init(_ text: String) {
        let (offset, rest) = text.keywordAndValue, (kind, value) = rest.keywordAndValue
        self.offset = Int(offset) ?? 0
        self.kind = kind
        func numbers(_ size: Int) -> Data {
            var bytes: [UInt8] = []
            for word in value.split(whereSeparator: \.isBlank) {
                let number = UInt64(truncatingIfNeeded: strtoll(String(word), nil, 0))
                bytes += (0..<size).reversed().map { UInt8(truncatingIfNeeded: number >> UInt64(8 * $0)) }
            }
            return bytes.isEmpty ? .never : .bytes(bytes)
        }
        switch kind {
        case "string": data = value.isEmpty ? .never : .bytes(Array(value.utf8))
        case "byte": data = numbers(1)
        case "short": data = numbers(2)
        case "long": data = numbers(4)
        case "filename": data = .fileName(value)
        default: data = .never
        }
    }

    static func isTest(_ text: String) -> Bool {
        var text = text.trimmedBlanks
        if text.hasPrefix("!") { text = String(text.dropFirst()).trimmedBlanks }
        let (offset, rest) = text.keywordAndValue
        return Int(offset) != nil && ["string", "byte", "short", "long", "filename"].contains(rest.keywordAndValue.0)
    }

    var length: Int {
        switch data {
        case .bytes(let bytes): bytes.count
        case .fileName(let name): name.utf8.count
        case .never: 0
        }
    }
}
