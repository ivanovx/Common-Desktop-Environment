// What the dialogs for the keyboard, the mouse, the bell, the screen and the
// windows set, in the form that the session manager and the resources have.

import Foundation

/// `_DT_SM_KEYBOARD_INFO`.
public struct KeyboardSettings: Equatable, Sendable {
    public var clickPercent: Int, repeats: Bool
    public init(clickPercent: Int, repeats: Bool) { (self.clickPercent, self.repeats) = (clickPercent, repeats) }
    /// The first value is a flag field that nobody reads.
    public var property: [Int] { [0, clickPercent, repeats ? 1 : 0] }
}

/// `_DT_SM_AUDIO_INFO`.
public struct BellSettings: Equatable, Sendable {
    public static let pitchRange = 82...9000
    /// Tenths of a second on the slider, milliseconds for the server.
    public static let durationUnit = 100, maximumDuration = 25

    public var percent: Int, pitch: Int, milliseconds: Int
    public init(percent: Int, pitch: Int, milliseconds: Int) {
        (self.percent, self.pitch, self.milliseconds) = (percent, pitch, milliseconds)
    }
    public var property: [Int] { [0, percent, pitch, milliseconds] }
}

/// `_DT_SM_POINTER_INFO` and the mouse resources.
public struct PointerSettings: Equatable, Sendable {
    public static let defaultDoubleClick = 500, doubleClickUnit = 100

    /// The logical button of each physical one.
    public var map: [UInt8]
    public var acceleration: Int, threshold: Int
    /// Milliseconds.
    public var doubleClick: Int

    public init(map: [UInt8], acceleration: Int, threshold: Int, doubleClick: Int) {
        (self.map, self.acceleration, self.threshold, self.doubleClick) = (map, acceleration, threshold, doubleClick)
    }

    /// Buttons 1 and 3 changed places (or 1 and 2 of a mouse with two).
    public var isLeftHanded: Bool {
        get { map.count > 1 && map[0] == (map.count == 2 ? 2 : 3) }
        set {
            guard map.count > 1, newValue != isLeftHanded else { return }
            let other = map.count == 2 ? 1 : 2
            (map[0], map[other]) = newValue ? (UInt8(other + 1), 1) : (1, UInt8(other + 1))
        }
    }

    public var doubleClickResource: String { "*multiClickTime: \(doubleClick)\n" }

    /// "buttons map acceleration threshold resource".
    public var property: String {
        "\(map.count) \(map.map(String.init).joined(separator: "_")) \(acceleration) \(threshold) *multiClickTime:\(doubleClick)\n"
    }

    /// Button 2 drags (transfer) or extends a selection (adjust).
    public static func button2Resource(transfers: Bool) -> String {
        "*enableBtn1Transfer: \(transfers ? "button2_transfer" : "True")\n"
    }
    public static func button2Transfers(_ resource: String?) -> Bool { resource?.lowercased() != "true" }
}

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

public struct SaverChoice: Equatable, Sendable {
    public var action: String, title: String
    public init(action: String, title: String) { (self.action, self.title) = (action, title) }

    /// The savers of DTSCREENSAVERLIST, or else of the database, by title.
    public static func list(variable: String?, actions: [String], title: (String) -> String?) -> [SaverChoice] {
        let listed = (variable ?? "").split(whereSeparator: \.isWhitespace).map(String.init)
        let names = listed.isEmpty ? actions.filter { $0.hasPrefix("StartDtscreen") } : listed
        var seen = Set<String>()
        // One without an action cannot run.
        return names.filter { seen.insert($0).inserted }.compactMap { name in title(name).map { SaverChoice(action: name, title: $0) } }
            .sorted { $0.title < $1.title }
    }

    /// Rows for the savers of the session. One is always on: the blank
    /// screen if none of them is here.
    public static func rows(of selected: [String], in list: [SaverChoice]) -> Set<Int> {
        let rows = Set(list.indices.filter { selected.contains(list[$0].action) })
        guard rows.isEmpty, !list.isEmpty else { return rows }
        return [list.firstIndex { $0.action == "StartDtscreenBlank" } ?? list.count - 1]
    }
}

/// How dtwm treats windows (Dtwm.c).
public struct WindowBehavior: Equatable, Sendable {
    public var followsPointer = false, raisesOnFocus = false, primariesOnTop = true, movesOpaque = true, usesIconBox = false

    public init() {}

    /// Defaults are those of the Swift dtwm.
    public init(_ resource: (String) -> String?) {
        func flag(_ name: String, _ standard: Bool) -> Bool {
            guard let text = resource(name)?.trimmingCharacters(in: .whitespaces).lowercased() else { return standard }
            return ["true", "yes", "on", "1"].contains(text)
        }
        followsPointer = resource("keyboardFocusPolicy")?.trimmingCharacters(in: .whitespaces).lowercased() == "pointer"
        raisesOnFocus = flag("focusAutoRaise", false)
        primariesOnTop = !flag("secondariesOnTop", false)
        movesOpaque = flag("moveOpaque", true)
        usesIconBox = flag("useIconBox", false)
    }

    /// Only what is different from `old`.
    public func resources(changedFrom old: WindowBehavior) -> String {
        var text = ""
        func flag(_ name: String, _ path: KeyPath<WindowBehavior, Bool>, inverse: Bool = false) {
            if self[keyPath: path] != old[keyPath: path] { text += "Dtwm*\(name): \(self[keyPath: path] != inverse ? "True" : "False")\n" }
        }
        if followsPointer != old.followsPointer { text += "Dtwm.keyboardFocusPolicy: \(followsPointer ? "pointer" : "explicit")\n" }
        flag("focusAutoRaise", \.raisesOnFocus)
        flag("secondariesOnTop", \.primariesOnTop, inverse: true)
        flag("moveOpaque", \.movesOpaque)
        flag("useIconBox", \.usesIconBox)
        return text
    }
}

/// `SmStateInfo.startState` and `confirmMode`.
public enum StartupMode {
    public static let resumeCurrent = 3, returnHome = 4, ask = 5
    public static let verbose = 1, quiet = 2
}
