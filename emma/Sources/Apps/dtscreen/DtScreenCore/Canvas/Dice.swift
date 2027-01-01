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
