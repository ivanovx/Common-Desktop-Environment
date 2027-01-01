// Порт на dtlogin/access.c.
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

struct AccessLexer {
    private let bytes: [UInt8]
    private var pos = 0
    private var nextIsEOF = false

    init(_ bytes: [UInt8]) { self.bytes = bytes }

    private mutating func getc() -> Int {
        guard pos < bytes.count else { return -1 }
        defer { pos += 1 }
        return Int(bytes[pos])
    }
    private mutating func ungetc(_ c: Int) { if c != -1 { pos -= 1 } }

    private static let hash = Int(UInt8(ascii: "#")), newline = 10
    private static let space = 32, tab = 9, backslash = Int(UInt8(ascii: "\\"))

    /// ReadWord. С eofAtEOL краят на реда завършва списъка (nil).
    mutating func readWord(eofAtEOL: Bool) -> String? {
        if nextIsEOF { nextIsEOF = false; return nil }
        var word: [UInt8] = []
        var quoted = false

        while true {
            var c = getc()
            var atLineEnd = (c == Self.newline || c == -1)

            if c == Self.hash {
                if quoted {
                    word.append(UInt8(c)); quoted = false; continue
                }
                repeat { c = getc() } while c != -1 && c != Self.newline
                atLineEnd = true
            }

            if atLineEnd {
                if c == -1 || (eofAtEOL && !quoted) {
                    ungetc(c)
                    if word.isEmpty { return nil }
                    nextIsEOF = true
                    return String(decoding: word, as: UTF8.self)
                }
            }
            if atLineEnd || c == Self.space || c == Self.tab {
                if !word.isEmpty {
                    ungetc(c)
                    return String(decoding: word, as: UTF8.self)
                }
                quoted = false
                continue
            }
            if c == Self.backslash && !quoted { quoted = true; continue }

            word.append(UInt8(c))
            quoted = false
        }
    }
}
