/// What the savers draw with.
public enum Ink: Equatable, Sendable {
    case black, white
    /// A colour of the ramp.
    case color(Int)
}

public struct Point: Equatable, Sendable {
    public var x: Int16, y: Int16
    public init(_ x: Int, _ y: Int) { (self.x, self.y) = (Int16(clamping: x), Int16(clamping: y)) }
}

public struct Segment: Equatable, Sendable {
    public var from: Point, to: Point
    public init(_ from: Point, _ to: Point) { (self.from, self.to) = (from, to) }
}

public struct Box: Equatable, Sendable {
    public var origin: Point, width: UInt16, height: UInt16
    public init(_ origin: Point, _ width: Int, _ height: Int) {
        self.origin = origin
        (self.width, self.height) = (UInt16(clamping: width), UInt16(clamping: height))
    }
}

/// One bit per pixel, the lowest bit first, rows filled up to whole bytes.
public struct Bitmap: Sendable {
    public let width: Int, height: Int
    public let bits: [UInt8]
}

public protocol Canvas: AnyObject {
    /// Everything black.
    func clear()
    func points(_ points: [Point], _ ink: Ink)
    func segments(_ segments: [Segment], _ ink: Ink)
    func boxes(_ boxes: [Box], _ ink: Ink)
    /// The other pixels of the bitmap become black.
    func bitmap(_ bitmap: Bitmap, at point: Point, _ ink: Ink)
}

/// The window and the settings of a saver.
public struct Scene: Sendable {
    public var width: Int, height: Int
    /// Colours in the ramp; 0 draws in black and white.
    public var colors: Int
    /// Bees, worms, rockets, points...: each saver counts something else.
    public var count: Int

    public init(width: Int, height: Int, colors: Int, count: Int) {
        self.width = max(1, width)
        self.height = max(1, height)
        self.colors = colors > 2 ? colors : 0
        self.count = max(1, count)
    }

    func ink(_ index: Int) -> Ink { colors > 0 ? .color(index % colors) : .white }
    func box(_ x: Int, _ y: Int, _ width: Int, _ height: Int) -> Box { Box(Point(x, y), width, height) }
}

/// One saver in one window.
public protocol Saver: AnyObject {
    /// Draws the next picture. `now` is in seconds, from any moment on.
    func draw(on canvas: Canvas, now: Double)
}

/// The random numbers of a saver.
public final class Dice {
    private var generator: any RandomNumberGenerator
    public init(_ generator: any RandomNumberGenerator = SystemRandomNumberGenerator()) { self.generator = generator }

    /// 0..<limit; 0 when there is nothing to choose from.
    func below(_ limit: Int) -> Int { limit > 1 ? Int(generator.next() % UInt64(limit)) : 0 }
    func between(_ low: Int, _ high: Int) -> Int { low + below(high - low + 1) }
    func real(_ low: Double, _ high: Double) -> Double { low + Double(generator.next() >> 11) / Double(1 << 53) * (high - low) }
    /// About as often below as above zero.
    func around(_ width: Int) -> Int { below(width) - width / 2 }
    /// True once in `times`.
    func once(in times: Int) -> Bool { below(times) == 0 }
}

/// The nearest pixel; far away ones stay far away.
func pixel(_ value: Double) -> Int { value.isFinite ? Int(min(max(value, -100_000), 100_000)) : 100_000 }
