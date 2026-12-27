// Порт на dtlogin/access.c.
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).

public enum PatternMatcher {
    /// patternMatch: * (всеки низ), ? (един знак), \ (екраниране).
    /// Точен превод на C функцията, включително особеността, че след '*'
    /// търсенето започва от текущия знак и не успява в края на низа
    /// ("ab" не съвпада с "ab**").
    public static func match(_ string: String?, _ pattern: String) -> Bool {
        match(Array((string ?? "").utf8), 0, Array(pattern.utf8), 0)
    }

    private static func at(_ a: [UInt8], _ i: Int) -> UInt8 { i >= 0 && i < a.count ? a[i] : 0 }

    private static func match(_ s: [UInt8], _ start: Int, _ p: [UInt8], _ patStart: Int) -> Bool {
        var si = start, pi = patStart
        let star = UInt8(ascii: "*"), question = UInt8(ascii: "?"), backslash = UInt8(ascii: "\\")
        while true {
            let sc = at(s, si); si += 1
            var pc = at(p, pi); pi += 1
            switch pc {
            case star:
                if at(p, pi) == 0 { return true }
                si -= 1
                while at(s, si) != 0 {
                    if match(s, si, p, pi) { return true }
                    si += 1
                }
                return false
            case question:
                if sc == 0 { return false }
            case 0:
                return sc == 0
            default:
                if pc == backslash { pc = at(p, pi); pi += 1 }
                if pc != sc { return false }
            }
        }
    }
}
