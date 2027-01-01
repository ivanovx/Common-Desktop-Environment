import EDSSystemPaths
import Foundation

public enum ColorNames {
    nonisolated(unsafe) private static var table: [String: RGBA]?

    /// `#rgb`, `#rrggbb`, `#rrrgggbbb`, `#rrrrggggbbbb`, `None` или име от rgb.txt.
    public static func parse(_ spec: String) -> RGBA? {
        let s = spec.trimmingCharacters(in: .whitespaces)
        if s.isEmpty { return nil }
        if s.lowercased() == "none" { return .transparent }
        if s.hasPrefix("#") {
            let hex = String(s.dropFirst())
            guard hex.count % 3 == 0, hex.count >= 3, hex.count <= 12,
                  hex.allSatisfy({ $0.isHexDigit }) else { return nil }
            let n = hex.count / 3
            func comp(_ i: Int) -> UInt8 {
                let start = hex.index(hex.startIndex, offsetBy: i * n)
                let part = String(hex[start..<hex.index(start, offsetBy: n)])
                let v = Double(UInt32(part, radix: 16) ?? 0)
                let maxV = Double((1 << (4 * n)) - 1)
                return UInt8((v / maxV * 255).rounded())
            }
            return RGBA(r: comp(0), g: comp(1), b: comp(2))
        }
        return lookup(s)
    }

    private static func lookup(_ name: String) -> RGBA? {
        if table == nil { table = loadTable() }
        return table?[name.lowercased().replacingOccurrences(of: " ", with: "")]
    }

    private static func loadTable() -> [String: RGBA] {
        var t: [String: RGBA] = [
            "black": RGBA(r: 0, g: 0, b: 0), "white": RGBA(r: 255, g: 255, b: 255),
            "red": RGBA(r: 255, g: 0, b: 0), "green": RGBA(r: 0, g: 255, b: 0),
            "blue": RGBA(r: 0, g: 0, b: 255), "yellow": RGBA(r: 255, g: 255, b: 0),
            "gray": RGBA(r: 190, g: 190, b: 190), "grey": RGBA(r: 190, g: 190, b: 190),
            "lightgray": RGBA(r: 211, g: 211, b: 211), "darkgray": RGBA(r: 169, g: 169, b: 169),
            "cyan": RGBA(r: 0, g: 255, b: 255), "magenta": RGBA(r: 255, g: 0, b: 255),
        ]
        for path in SystemPaths.current.colorNames {
            guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { continue }
            for line in text.split(separator: "\n") where !line.hasPrefix("!") {
                let f = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
                guard f.count >= 4, let r = UInt8(f[0]), let g = UInt8(f[1]), let b = UInt8(f[2]) else { continue }
                t[f[3...].joined().lowercased()] = RGBA(r: r, g: g, b: b)
            }
            break
        }
        // grayNN / greyNN, ако липсва rgb.txt
        for n in 0...100 {
            let v = UInt8((Double(n) * 255 / 100).rounded())
            for p in ["gray", "grey"] where t["\(p)\(n)"] == nil { t["\(p)\(n)"] = RGBA(r: v, g: v, b: v) }
        }
        return t
    }
}
