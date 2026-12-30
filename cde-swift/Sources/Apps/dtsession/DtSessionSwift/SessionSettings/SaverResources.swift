/// The screen saver and lock settings (C smSaverRes), in seconds; -1 when
/// not set, 0 for never.
struct SaverResources: Equatable {
    /// Black, as the screen is without a saver too: it needs no program.
    static let blank = "StartDtscreenBlank"

    var cycleTimeout = -1
    var lockTimeout = -1
    var saverTimeout = -1
    var random = false
    /// The actions of the savers.
    var saverList = ""

    /// When the server shall tell that nobody is there; nil when the user
    /// has not said, 0 for never.
    var serverTimeout: Int? {
        guard saverTimeout > -1 || lockTimeout > -1 else { return nil }
        return [saverTimeout, lockTimeout].filter { $0 > 0 }.min() ?? 0
    }

    /// The savers to run one after the other; none for a black screen.
    var savers: [String] {
        let names = saverList.split(whereSeparator: \.isWhitespace).map(String.init)
        return saverTimeout > 0 && names != [Self.blank] ? names : []
    }

    /// How long until the screen is locked, when nobody has touched
    /// anything for `idle` seconds already; nil for never.
    func lockDelay(idle: Double) -> Double? {
        lockTimeout > 0 ? max(0, Double(lockTimeout) - idle) : nil
    }
}
