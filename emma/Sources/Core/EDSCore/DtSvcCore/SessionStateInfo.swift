// The state that the session manager and the Style Manager share.

/// `SmStateInfo` (DtSvc SessionP.h), the 13 CARDINALs of _DT_SM_STATE_INFO.
public struct SessionStateInfo: Equatable, Sendable {
    public struct Flags: OptionSet, Sendable {
        public init(rawValue: UInt) { self.rawValue = rawValue }
        public let rawValue: UInt
        public static let start = Flags(rawValue: 1 << 0)
        public static let confirm = Flags(rawValue: 1 << 1)
        public static let compat = Flags(rawValue: 1 << 2)
        public static let send = Flags(rawValue: 1 << 3)
        public static let cover = Flags(rawValue: 1 << 4)
        public static let lockOnTimeout = Flags(rawValue: 1 << 5)
        public static let lockOnTimeoutStatus = Flags(rawValue: 1 << 6)
        public static let cycleTimeout = Flags(rawValue: 1 << 7)
        public static let lockTimeout = Flags(rawValue: 1 << 8)
        public static let saverTimeout = Flags(rawValue: 1 << 9)
        public static let random = Flags(rawValue: 1 << 10)
        public static let displaySpecific = Flags(rawValue: 1 << 11)
        public static let all: Flags = [.start, .confirm, .compat, .send, .cover, .lockOnTimeout,
                                 .lockOnTimeoutStatus, .cycleTimeout,
                                 .lockTimeout, .saverTimeout, .random, .displaySpecific]
    }

    public var flags: Flags = .all
    public var startState = 0
    public var confirmMode = 0
    public var compatMode = false
    public var sendSettings = false
    public var coverScreen = false
    public var lockOnTimeout = false
    public var lockOnTimeoutStatus = false
    public var cycleTimeout = 0
    public var lockTimeout = 0
    public var saverTimeout = 0
    public var random = false
    public var displaySpecific = false

    public var cardinals: [UInt] {
        [flags.rawValue, UInt(startState), UInt(confirmMode), compatMode ? 1 : 0, sendSettings ? 1 : 0,
         coverScreen ? 1 : 0, lockOnTimeout ? 1 : 0, lockOnTimeoutStatus ? 1 : 0,
         UInt(bitPattern: cycleTimeout), UInt(bitPattern: lockTimeout), UInt(bitPattern: saverTimeout),
         random ? 1 : 0, displaySpecific ? 1 : 0]
    }

    public init() {}

    public init?(_ values: [UInt]) {
        guard values.count >= 13 else { return nil }
        func signed(_ value: UInt) -> Int { Int(Int32(truncatingIfNeeded: value)) }
        flags = Flags(rawValue: values[0])
        startState = signed(values[1])
        confirmMode = signed(values[2])
        compatMode = values[3] != 0
        sendSettings = values[4] != 0
        coverScreen = values[5] != 0
        lockOnTimeout = values[6] != 0
        lockOnTimeoutStatus = values[7] != 0
        cycleTimeout = signed(values[8])
        lockTimeout = signed(values[9])
        saverTimeout = signed(values[10])
        random = values[11] != 0
        displaySpecific = values[12] != 0
    }
}
