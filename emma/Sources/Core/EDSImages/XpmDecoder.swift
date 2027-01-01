import Foundation

public enum XpmDecoder {
    public static func decode(_ text: String) -> RGBAImage? {
        let strings = quotedStrings(text)
        guard let header = strings.first else { return nil }
        let h = header.split(whereSeparator: \.isWhitespace).compactMap { Int($0) }
        guard h.count >= 4 else { return nil }
        let (w, ht, ncolors, cpp) = (h[0], h[1], h[2], h[3])
        guard w > 0, ht > 0, ncolors > 0, cpp > 0, strings.count >= 1 + ncolors + ht else { return nil }

        var palette: [String: RGBA] = [:]
        for i in 0..<ncolors {
            let line = strings[1 + i]
            guard line.count >= cpp else { return nil }
            let key = String(line.prefix(cpp))
            let rest = String(line.dropFirst(cpp))
            if let c = pickColor(rest) { palette[key] = c }
        }

        var pixels: [RGBA] = []
        pixels.reserveCapacity(w * ht)
        for row in 0..<ht {
            let chars = Array(strings[1 + ncolors + row])
            for x in 0..<w {
                let start = x * cpp
                guard start + cpp <= chars.count else { pixels.append(.transparent); continue }
                let key = String(chars[start..<start + cpp])
                pixels.append(palette[key] ?? .transparent)
            }
        }
        return RGBAImage(width: w, height: ht, pixels: pixels, hotSpot: h.count >= 6 ? HotSpot(x: h[4], y: h[5]) : nil)
    }

    /// Всички низове в двойни кавички (без съдържанието на коментарите).
    static func quotedStrings(_ text: String) -> [String] {
        var result: [String] = []
        var current = ""
        var inString = false
        var inComment = false
        var prev: Character = " "
        for ch in text {
            if inComment {
                if prev == "*" && ch == "/" { inComment = false }
            } else if inString {
                if ch == "\"" { result.append(current); current = ""; inString = false }
                else { current.append(ch) }
            } else if ch == "\"" {
                inString = true
            } else if prev == "/" && ch == "*" {
                inComment = true
            }
            prev = ch
        }
        return result
    }

    /// От „c #FF0000 m white s name“ избира c, после g, g4, m.
    static func pickColor(_ spec: String) -> RGBA? {
        let keys: Set<String> = ["m", "s", "g4", "g", "c"]
        let tokens = spec.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
        var values: [String: String] = [:]
        var i = 0
        while i < tokens.count {
            if keys.contains(tokens[i]) {
                let k = tokens[i]
                var parts: [String] = []
                i += 1
                while i < tokens.count, !keys.contains(tokens[i]) { parts.append(tokens[i]); i += 1 }
                values[k] = parts.joined(separator: " ")
            } else { i += 1 }
        }
        for k in ["c", "g", "g4", "m"] {
            if let v = values[k], let c = ColorNames.parse(v) { return c }
        }
        return nil
    }
}
