import Foundation

/// The number in the "$KEY:" line, which tells whether a file was changed
/// after Create Action wrote it (`CalculateMagicCookie`).
public enum MagicCookie {
    static let headerLines = 13

    public static func compute(_ bytes: [UInt8]) -> Int {
        var sum: Int32 = 0, lines = 0, words = 0, characters = 0
        var previous: Int32 = 48, inWord = false, index = 0
        while index < bytes.count {
            let byte = bytes[index]
            index += 1
            if byte == UInt8(ascii: "#") {
                // A comment and its newline do not count.
                while index < bytes.count, bytes[index] != 10 { index += 1 }
                index += 1
                continue
            }
            let value = Int32(byte)
            sum = sum &+ value &* (previous % 10)
            previous = value
            characters += 1
            if byte == 10 { lines += 1 }
            if byte == 32 || byte == 10 || byte == 9 {
                inWord = false
            } else if !inWord {
                inWord = true
                words += 1
            }
        }
        let id = 2999 * lines + 353 * words + 113 * characters + Int(sum)
        return id % 10000 // As C's %, negative stays negative.
    }

    /// Puts the cookie of `text` into its "$KEY: nnnnn" line (`SetCookie`).
    public static func stamp(_ text: String) -> String {
        let cookie = String(compute(Array(text.utf8)))
        var lines = text.components(separatedBy: "\n")
        for index in lines.indices.prefix(headerLines) {
            guard let key = lines[index].range(of: "$KEY: ") else { continue }
            let old = lines[index][key.upperBound...]
            let width = max(5, cookie.count)
            let padded = cookie.padding(toLength: width, withPad: " ", startingAt: 0)
            lines[index] = String(lines[index][..<key.upperBound]) + padded + old.dropFirst(min(width, old.count))
            break
        }
        return lines.joined(separator: "\n")
    }

    public enum Check: Equatable {
        case good, missing, altered
    }

    /// `CheckCookie`.
    public static func check(_ text: String) -> Check {
        for line in text.components(separatedBy: "\n").prefix(headerLines) {
            guard let key = line.range(of: "$KEY:") else { continue }
            let number = line[key.upperBound...].trimmingCharacters(in: .whitespaces)
            guard let old = Int(number.prefix { $0 == "-" || $0.isNumber }) else { return .altered }
            return old == compute(Array(text.utf8)) ? .good : .altered
        }
        return .missing
    }
}
