/// One bit per pixel, the lowest bit first, rows filled up to whole bytes.
public struct Bitmap: Sendable {
    public let width: Int, height: Int
    public let bits: [UInt8]
}
