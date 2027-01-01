import Foundation

/// A file of an X cursor theme (Xcursor(3)): the pictures of one cursor in
/// several sizes, and in several frames when it moves.
public struct XcursorFile: Equatable, Sendable {
    public struct Image: Equatable, Sendable {
        /// The size it is meant for; the picture may be larger.
        public var nominalSize: Int
        public var width: Int, height: Int
        public var hotSpot: HotSpot
        /// How long the frame stays, in milliseconds.
        public var delay: Int
        /// Premultiplied ARGB32, row by row, as Cairo has them.
        public var pixels: [UInt32]

        public init(nominalSize: Int, width: Int, height: Int, hotSpot: HotSpot, delay: Int = 0, pixels: [UInt32]) {
            self.nominalSize = nominalSize
            self.width = width
            self.height = height
            self.hotSpot = hotSpot
            self.delay = delay
            self.pixels = pixels
        }
    }

    public var images: [Image]

    public init(images: [Image]) { self.images = images }

    /// "Xcur", as a little-endian number.
    private static let magic: UInt32 = 0x7275_6358
    private static let imageType: UInt32 = 0xFFFD_0002
    private static let fileHeader = 16, entrySize = 12, imageHeader = 36
    /// XCURSOR_IMAGE_MAX_SIZE is 0x7fff; no cursor is near it.
    private static let largest = 1024

    // MARK: writing

    public var data: Data {
        var data = Data()
        func put(_ values: Int...) {
            for value in values { withUnsafeBytes(of: UInt32(value).littleEndian) { data.append(contentsOf: $0) } }
        }
        put(Int(Self.magic), Self.fileHeader, 0x10000, images.count)
        var position = Self.fileHeader + images.count * Self.entrySize
        for image in images {
            put(Int(Self.imageType), image.nominalSize, position)
            position += Self.imageHeader + image.pixels.count * 4
        }
        for image in images {
            put(Self.imageHeader, Int(Self.imageType), image.nominalSize, 1, image.width, image.height,
                image.hotSpot.x, image.hotSpot.y, image.delay)
            for pixel in image.pixels { withUnsafeBytes(of: pixel.littleEndian) { data.append(contentsOf: $0) } }
        }
        return data
    }

    // MARK: reading

    /// Nil when it is no cursor file; broken pictures are left out.
    public init?(_ data: Data) {
        let bytes = [UInt8](data)
        func word(_ offset: Int) -> Int? {
            guard offset >= 0, offset + 4 <= bytes.count else { return nil }
            return Int(bytes[offset]) | Int(bytes[offset + 1]) << 8 | Int(bytes[offset + 2]) << 16 | Int(bytes[offset + 3]) << 24
        }
        guard word(0) == Int(Self.magic), let header = word(4), let count = word(12), count <= 4096 else { return nil }
        images = []
        for index in 0..<count {
            let entry = header + index * Self.entrySize
            guard word(entry) == Int(Self.imageType), let size = word(entry + 4), let start = word(entry + 8),
                  let length = word(start), let width = word(start + 16), let height = word(start + 20),
                  let x = word(start + 24), let y = word(start + 28), let delay = word(start + 32),
                  (1...Self.largest).contains(width), (1...Self.largest).contains(height),
                  start + length + width * height * 4 <= bytes.count else { continue }
            let pixels = (0..<width * height).map { UInt32(word(start + length + $0 * 4) ?? 0) }
            images.append(Image(nominalSize: size, width: width, height: height, hotSpot: HotSpot(x: x, y: y),
                                delay: delay, pixels: pixels))
        }
    }

    /// The first picture of the size nearest to `size`.
    public func image(size: Int) -> Image? {
        images.enumerated().min { (abs($0.element.nominalSize - size), $0.offset) < (abs($1.element.nominalSize - size), $1.offset) }?
            .element
    }
}
