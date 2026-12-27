/// The screen dialog (Screen.c). Times in minutes, as the sliders have them.
public struct ScreenSettings: Equatable, Sendable {
    public static let timeoutRange = 1...120, cycleRange = 0...120
    public static let standard = ScreenSettings(saverMinutes: 10, lockMinutes: 30, cycleMinutes: 3, isSaverOn: true, isLockOn: false)

    public var saverMinutes: Int, lockMinutes: Int, cycleMinutes: Int
    public var isSaverOn: Bool, isLockOn: Bool

    public init(saverMinutes: Int, lockMinutes: Int, cycleMinutes: Int, isSaverOn: Bool, isLockOn: Bool) {
        (self.saverMinutes, self.lockMinutes, self.cycleMinutes) = (saverMinutes, lockMinutes, cycleMinutes)
        (self.isSaverOn, self.isLockOn) = (isSaverOn, isLockOn)
    }

    /// From the state of the session, in seconds. A time that is off leaves no
    /// trace there, so the sliders keep theirs in `timeoutScale`, `lockoutScale`.
    public init(saver: Int, lock: Int, cycle: Int, timeoutScale: Int?, lockoutScale: Int?) {
        func minutes(_ seconds: Int, _ kept: Int?, _ other: Int) -> Int {
            let value = seconds > 0 ? (seconds + 59) / 60 : kept ?? other
            return min(max(value, Self.timeoutRange.lowerBound), Self.timeoutRange.upperBound)
        }
        self.init(saverMinutes: minutes(saver, timeoutScale, Self.standard.saverMinutes),
                  lockMinutes: minutes(lock, lockoutScale, Self.standard.lockMinutes),
                  cycleMinutes: min(max(cycle / 60, 0), Self.cycleRange.upperBound), isSaverOn: saver > 0, isLockOn: lock > 0)
    }

    /// Seconds, 0 when it is off.
    public var saverTimeout: Int { isSaverOn ? saverMinutes * 60 : 0 }
    public var lockTimeout: Int { isLockOn ? lockMinutes * 60 : 0 }
    public var cycleTimeout: Int { cycleMinutes * 60 }
    /// When the X server tells the session manager: the sooner of both.
    public var serverTimeout: Int { [saverTimeout, lockTimeout].filter { $0 > 0 }.min() ?? 0 }

    public var scaleResources: String {
        (isSaverOn ? "" : "Dtstyle*timeoutScale: \(saverMinutes)\n") + (isLockOn ? "" : "Dtstyle*lockoutScale: \(lockMinutes)\n")
    }

    /// `_DT_SM_SCREEN_INFO`: the arguments of XSetScreenSaver.
    public func property(preferBlanking: Int, allowExposures: Int) -> [Int] {
        [0, serverTimeout, cycleTimeout, preferBlanking, allowExposures]
    }
}
