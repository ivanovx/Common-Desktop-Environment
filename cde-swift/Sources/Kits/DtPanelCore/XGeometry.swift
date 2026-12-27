import Foundation

/// Swift еквивалент на `XParseGeometry` (Xlib) – нужен за PANEL_GEOMETRY и CLIENT_GEOMETRY.
/// Формат: `[=][<ширина>{xX}<височина>][{+-}<x>{+-}<y>]`
public struct XGeometry: Equatable, Sendable {
    public struct Flags: OptionSet, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let x = Flags(rawValue: 1)          // XValue
        public static let y = Flags(rawValue: 2)          // YValue
        public static let width = Flags(rawValue: 4)      // WidthValue
        public static let height = Flags(rawValue: 8)     // HeightValue
        public static let xNegative = Flags(rawValue: 16) // XNegative
        public static let yNegative = Flags(rawValue: 32) // YNegative
    }

    public var flags: Flags
    public var x: Int
    public var y: Int
    public var width: Int
    public var height: Int

    public init(flags: Flags = [], x: Int = 0, y: Int = 0, width: Int = 0, height: Int = 0) {
        self.flags = flags
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    /// Връща `nil` при невалиден низ (както XParseGeometry връща маска 0).
    public static func parse(_ string: String) -> XGeometry? {
        let s = Array(string.trimmingCharacters(in: .whitespaces).utf8)
        var i = 0
        if s.isEmpty { return nil }

        func peek() -> UInt8? { i < s.count ? s[i] : nil }
        func readInt() -> Int? {
            let start = i
            var v = 0
            while let c = peek(), c >= 48, c <= 57 {
                v = v &* 10 &+ Int(c - 48)
                i += 1
            }
            return i > start ? v : nil
        }
        func isX(_ c: UInt8?) -> Bool { c == UInt8(ascii: "x") || c == UInt8(ascii: "X") }
        func isSign(_ c: UInt8?) -> Bool { c == UInt8(ascii: "+") || c == UInt8(ascii: "-") }

        var g = XGeometry()
        if peek() == UInt8(ascii: "=") { i += 1 }

        if !isSign(peek()) && !isX(peek()) {
            guard let w = readInt() else { return nil }
            g.width = w
            g.flags.insert(.width)
        }
        if isX(peek()) {
            i += 1
            guard let h = readInt() else { return nil }
            g.height = h
            g.flags.insert(.height)
        }
        if isSign(peek()) {
            let neg = peek() == UInt8(ascii: "-")
            i += 1
            guard let v = readInt() else { return nil }
            g.x = neg ? -v : v
            g.flags.insert(.x)
            if neg { g.flags.insert(.xNegative) }
            if isSign(peek()) {
                let negY = peek() == UInt8(ascii: "-")
                i += 1
                guard let vy = readInt() else { return nil }
                g.y = negY ? -vy : vy
                g.flags.insert(.y)
                if negY { g.flags.insert(.yNegative) }
            }
        }
        if i != s.count || g.flags.isEmpty { return nil }
        return g
    }

    /// Превръща геометрията в абсолютни координати спрямо размера на екрана
    /// (отрицателните отмествания се броят от дясно/долу, както в X11).
    public func resolved(screenWidth: Int, screenHeight: Int,
                         defaultWidth: Int, defaultHeight: Int)
        -> (x: Int, y: Int, width: Int, height: Int)
    {
        let w = flags.contains(.width) ? width : defaultWidth
        let h = flags.contains(.height) ? height : defaultHeight
        var px = flags.contains(.x) ? x : (screenWidth - w) / 2
        var py = flags.contains(.y) ? y : screenHeight - h
        if flags.contains(.xNegative) { px = screenWidth + x - w }
        if flags.contains(.yNegative) { py = screenHeight + y - h }
        return (px, py, w, h)
    }
}
