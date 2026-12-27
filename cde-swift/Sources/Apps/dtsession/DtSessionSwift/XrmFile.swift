import Foundation
#if canImport(Glibc)
import Glibc
#endif

/// The subset of the Xrm file syntax the session files use: comments,
/// `#` directives (ignored), continued lines, `name: value` with the value
/// escapes `\n`, `\\`, `\ ` and `\ooo`.
enum XrmFile {
    static func parse(_ text: String) -> [(String, String)] {
        var result: [(String, String)] = []
        var logical = ""
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        for (index, rawLine) in lines.enumerated() {
            var line = Substring(rawLine)
            if line.hasSuffix("\r") { line = line.dropLast() }
            // An odd number of trailing backslashes continues the line.
            let trailing = line.reversed().prefix(while: { $0 == "\\" }).count
            if trailing % 2 == 1 && index + 1 < lines.count {
                logical += line.dropLast()
                continue
            }
            logical += line
            defer { logical = "" }
            let trimmed = logical.drop(while: { $0 == " " || $0 == "\t" })
            guard let first = trimmed.first, first != "!", first != "#",
                  let colon = trimmed.firstIndex(of: ":") else { continue }
            let key = trimmed[..<colon].trimmingCharacters(in: .whitespaces)
            guard !key.isEmpty else { continue }
            let value = trimmed[trimmed.index(after: colon)...].drop(while: { $0 == " " || $0 == "\t" })
            result.append((key, unescape(value)))
        }
        return result
    }

    static func escape(_ value: String) -> String {
        var result = ""
        for (offset, character) in value.enumerated() {
            switch character {
            case "\\": result += "\\\\"
            case "\n": result += "\\n"
            case "\r": result += "\\015"
            case " " where offset == 0, "\t" where offset == 0: result += "\\" + String(character)
            default: result.append(character)
            }
        }
        return result
    }

    static func unescape(_ value: Substring) -> String {
        var bytes: [UInt8] = []
        let source = Array(value.utf8)
        var index = 0
        while index < source.count {
            let byte = source[index]
            guard byte == UInt8(ascii: "\\"), index + 1 < source.count else {
                bytes.append(byte); index += 1; continue
            }
            let next = source[index + 1]
            if next == UInt8(ascii: "n") {
                bytes.append(10); index += 2
            } else if index + 3 < source.count,
                      (UInt8(ascii: "0")...UInt8(ascii: "7")).contains(next),
                      (UInt8(ascii: "0")...UInt8(ascii: "7")).contains(source[index + 2]),
                      (UInt8(ascii: "0")...UInt8(ascii: "7")).contains(source[index + 3]) {
                let octal = (Int(next) - 48) * 64 + (Int(source[index + 2]) - 48) * 8 + Int(source[index + 3]) - 48
                bytes.append(UInt8(truncatingIfNeeded: octal)); index += 4
            } else {
                bytes.append(next); index += 2
            }
        }
        return String(decoding: bytes, as: UTF8.self)
    }
}
