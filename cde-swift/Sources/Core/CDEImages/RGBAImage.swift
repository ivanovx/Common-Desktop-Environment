import Foundation

public struct RGBAImage: Equatable, Sendable {
    public var width: Int
    public var height: Int
    public var pixels: [RGBA]
    /// Only an image of a cursor has one.
    public var hotSpot: HotSpot?

    public init(width: Int, height: Int, pixels: [RGBA], hotSpot: HotSpot? = nil) {
        self.width = width; self.height = height; self.pixels = pixels; self.hotSpot = hotSpot
    }
}

public extension RGBAImage {
    /// Мащабиране „най-близък съсед“ – използва се, ако иконата е по-голяма от клетката.
    func scaledNearest(toWidth w: Int, height h: Int) -> RGBAImage {
        guard w > 0, h > 0, width > 0, height > 0 else { return self }
        var out: [RGBA] = []
        out.reserveCapacity(w * h)
        for y in 0..<h {
            let sy = min(height - 1, y * height / h)
            for x in 0..<w {
                out.append(pixels[sy * width + min(width - 1, x * width / w)])
            }
        }
        return RGBAImage(width: w, height: h, pixels: out)
    }

    /// Вписва изображението в квадрат `size` x `size`, запазвайки пропорциите (само намаляване).
    func fitted(into size: Int) -> RGBAImage {
        guard width > size || height > size else { return self }
        let f = Double(size) / Double(max(width, height))
        return scaledNearest(toWidth: max(1, Int(Double(width) * f)), height: max(1, Int(Double(height) * f)))
    }

    /// Преоразмерява нагоре или надолу, за да запълни максимално квадрат, без да деформира иконата.
    func resized(toFit size: Int) -> RGBAImage {
        guard size > 0, width > 0, height > 0 else { return self }
        let scale = Double(size) / Double(max(width, height))
        return scaledNearest(
            toWidth: max(1, Int((Double(width) * scale).rounded())),
            height: max(1, Int((Double(height) * scale).rounded()))
        )
    }
}
