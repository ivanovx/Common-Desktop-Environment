import MotifGraphics

/// Малък помощник за 0xRRGGBB цветове.
struct RGB: Hashable {
    var value: UInt32
    init(_ v: UInt32) { value = v }
    var r: Int { Int((value >> 16) & 0xFF) }
    var g: Int { Int((value >> 8) & 0xFF) }
    var b: Int { Int(value & 0xFF) }

    func scaled(_ f: Double) -> RGB {
        func c(_ v: Int) -> UInt32 { UInt32(max(0, min(255, Int(Double(v) * f)))) }
        return RGB(c(r) << 16 | c(g) << 8 | c(b))
    }
    var lighter: RGB { scaled(1.35) }
    var darker: RGB { scaled(0.55) }
}

enum Palette {
    static let text = RGB(0x000000)
}

typealias Rect = PixelRect

extension PixelRect {
    func contains(_ px: Int, _ py: Int) -> Bool { contains(x: px, y: py) }

    func intersects(_ other: PixelRect) -> Bool {
        x < other.maxX && other.x < maxX && y < other.maxY && other.y < maxY
    }
}
