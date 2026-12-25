/// The savers by name, with their usual speed (LockProcs in resource.c and
/// the app-defaults file Dtscreen).
public enum SaverMode: String, CaseIterable, Sendable {
    case hop, qix, image, life, swarm, rotor, pyro, flame, worm, blank, random

    public struct Settings: Equatable, Sendable {
        /// Microseconds between two pictures.
        public var delay: Int
        public var count: Int
        public var saturation: Double
    }

    /// A name or the beginning of one, as on the command line.
    public init?(prefix: String) {
        let name = prefix.lowercased()
        guard !name.isEmpty, let mode = Self(rawValue: name) ?? Self.allCases.first(where: { $0.rawValue.hasPrefix(name) }) else {
            return nil
        }
        self = mode
    }

    public var settings: Settings {
        switch self {
        case .hop: return Settings(delay: 500_000, count: 1000, saturation: 1)
        case .qix: return Settings(delay: 30_000, count: 64, saturation: 1)
        case .image: return Settings(delay: 2_000_000, count: 8, saturation: 0.3)
        case .life: return Settings(delay: 1_000_000, count: 100, saturation: 1)
        case .swarm: return Settings(delay: 10_000, count: 100, saturation: 1)
        case .rotor: return Settings(delay: 10_000, count: 4, saturation: 0.4)
        case .pyro: return Settings(delay: 15_000, count: 40, saturation: 1)
        case .flame: return Settings(delay: 10_000, count: 20, saturation: 1)
        case .worm: return Settings(delay: 10_000, count: 20, saturation: 1)
        case .blank: return Settings(delay: 5_000_000, count: 1, saturation: 1)
        case .random: return Settings(delay: 200_000, count: 100, saturation: 1)
        }
    }

    public var summary: String {
        switch self {
        case .hop: return "hopalong iterated fractals"
        case .qix: return "spinning lines"
        case .image: return "jumping pictures"
        case .life: return "Conway's game of Life"
        case .swarm: return "swarm of bees"
        case .rotor: return "Tom's Roto-Rooter"
        case .pyro: return "fireworks"
        case .flame: return "cosmic flame fractals"
        case .worm: return "wiggly worms"
        case .blank: return "blank screen"
        case .random: return "one of the above, but not blank"
        }
    }

    /// Itself, or one of the others for `random`.
    public func chosen(_ dice: Dice) -> SaverMode {
        let modes = Self.allCases.filter { $0 != .random && $0 != .blank }
        return self == .random ? modes[dice.below(modes.count)] : self
    }

    public func saver(_ scene: Scene, _ dice: Dice) -> Saver {
        switch self {
        case .hop: return Hop(scene, dice)
        case .qix: return Qix(scene, dice)
        case .image: return Logos(scene, dice)
        case .life: return Life(scene, dice)
        case .swarm: return Swarm(scene, dice)
        case .rotor: return Rotor(scene, dice)
        case .pyro: return Pyro(scene, dice)
        case .flame: return Flame(scene, dice)
        case .worm: return Worms(scene, dice)
        case .blank: return Blank()
        case .random: return chosen(dice).saver(scene, dice)
        }
    }
}

/// `hsbramp` once round the colour wheel, at full brightness.
public func colorRamp(count: Int, saturation: Double) -> [(red: UInt8, green: UInt8, blue: UInt8)] {
    let saturation = min(max(saturation, 0), 1)
    return (0..<count).map { index in
        let hue = Double(index) * 6 / Double(count), sector = Int(hue), part = hue - Double(sector)
        func level(_ value: Double) -> UInt8 { UInt8(255 * value) }
        let low = level(1 - saturation), falling = level(1 - saturation * part), rising = level(1 - saturation * (1 - part))
        switch sector {
        case 0: return (255, rising, low)
        case 1: return (falling, 255, low)
        case 2: return (low, 255, rising)
        case 3: return (low, falling, 255)
        case 4: return (rising, low, 255)
        default: return (255, low, falling)
        }
    }
}

/// What the program that shows the saver tells it: DTSAVERINFO="<serial>
/// <count> <window> ...", windows in hexadecimal (DtSvc Saver.c).
public struct SaverInfo: Equatable, Sendable {
    public var serial: UInt16
    public var windows: [UInt]

    public init?(_ text: String) {
        let words = text.split(separator: " ")
        guard words.count >= 3, let serial = UInt16(words[0]), let count = Int(words[1]), count > 0 else { return nil }
        windows = words[2...].prefix(count).compactMap { UInt($0.hasPrefix("0x") ? $0.dropFirst(2) : $0, radix: 16) }
        guard windows.count == count else { return nil }
        self.serial = serial
    }
}
