// The text of a message as dtdspmsg prints it (dtdspmsg.c). It works on
// bytes: a catalog can be in any encoding.

public enum MessageTextError: Error, Equatable {
    /// `%s` and `%1$s` in the same message.
    case mixedOrder
    /// `%1s`: a number without `$`.
    case missingDollar
    /// An argument that was not given.
    case noArgument
    /// Neither `%s` nor `%ld`.
    case unknownConversion
}

public struct MessageText {
    public private(set) var output: [UInt8] = []

    /// `characterLength` gives the number of bytes of the character at the
    /// start; the second byte of some encodings looks like `%` or `\`.
    public init(_ message: [UInt8], arguments: [[UInt8]], hasEscapes: Bool,
                characterLength: (ArraySlice<UInt8>) -> Int = { _ in 1 }) {
        self.message = message
        self.arguments = arguments
        self.hasEscapes = hasEscapes
        do { try expand(characterLength) } catch { failure = error as? MessageTextError }
    }

    /// What ended the message early. `output` has the part before it.
    public private(set) var failure: MessageTextError?

    private let message: [UInt8]
    private let arguments: [[UInt8]]
    private let hasEscapes: Bool
    private var position = 0

    private var next: UInt8? { position < message.count ? message[position] : nil }

    private mutating func expand(_ characterLength: (ArraySlice<UInt8>) -> Int) throws {
        var argument = 0, isReordered: Bool?
        while let byte = next {
            if byte == UInt8(ascii: "\\"), hasEscapes {
                position += 1
                escape()
            } else if byte == UInt8(ascii: "%") {
                position += 1
                if next == UInt8(ascii: "%") {
                    output.append(byte)
                    position += 1
                    continue
                }
                let number = digits(radix: 10, limit: 9)
                guard isReordered == nil || isReordered == (number != nil) else { throw MessageTextError.mixedOrder }
                isReordered = number != nil
                if let number {
                    guard next == UInt8(ascii: "$") else { throw MessageTextError.missingDollar }
                    position += 1
                    argument = number - 1
                }
                guard arguments.indices.contains(argument) else { throw MessageTextError.noArgument }
                if next == UInt8(ascii: "s") {
                    position += 1
                } else if message[position...].starts(with: Array("ld".utf8)) {
                    position += 2
                } else {
                    throw MessageTextError.unknownConversion
                }
                output += arguments[argument]
                argument += 1
            } else {
                let length = min(max(1, characterLength(message[position...])), message.count - position)
                output += message[position..<position + length]
                position += length
            }
        }
    }

    private mutating func digits(radix: Int, limit: Int) -> Int? {
        var value = 0, count = 0
        while count < limit, let byte = next, let digit = Character(UnicodeScalar(byte)).hexDigitValue, digit < radix {
            value = value * radix + digit
            count += 1
            position += 1
        }
        return count > 0 ? value : nil
    }

    private mutating func escape() {
        guard let byte = next else { return }
        let simple: [Character: UInt8] = ["n": 10, "t": 9, "b": 8, "r": 13, "v": 11, "f": 12]
        if let code = simple[Character(UnicodeScalar(byte))] {
            output.append(code)
            position += 1
        } else if byte == UInt8(ascii: "x") {
            position += 1
            let start = position, value = digits(radix: 16, limit: 8) ?? 0
            if [2, 4].contains(position - start) {
                output.append(UInt8(truncatingIfNeeded: value))
            } else {
                // Not a code after all.
                position = start
                output.append(byte)
            }
        } else if (UInt8(ascii: "0")...UInt8(ascii: "7")).contains(byte) {
            let start = position, value = digits(radix: 8, limit: 3) ?? 0
            if value > 255 {
                position = start + 1
                output.append(byte)
            } else {
                output.append(UInt8(value))
            }
        } else {
            output.append(byte)
            position += 1
        }
    }
}

/// `[-s setno] catname msgno ['default' arg …]`; -s can also come second.
public struct MessageRequest: Equatable {
    public var set: Int32 = 1
    public var catalog = ""
    public var message: Int32 = 0
    public var text = ""
    public var arguments: [String] = []

    public init?(_ arguments: [String]) {
        var rest = arguments[...]
        func option(_ request: inout MessageRequest) -> Bool {
            guard rest.first == "-s" else { return true }
            guard rest.count >= 2, let number = Int32(rest[rest.startIndex + 1]) else { return false }
            request.set = number
            rest = rest.dropFirst(2)
            return true
        }
        guard option(&self), let name = rest.popFirst(), option(&self),
              let number = rest.popFirst().flatMap({ Int32($0) }) else { return nil }
        catalog = name
        message = number
        text = rest.popFirst() ?? ""
        self.arguments = Array(rest)
    }
}
