// The X server settings of a session, `dt.settings` (C SmRestore.c
// RestoreSettings, SmSave.c QueryServerSettings/SaveCustomizeSettings):
// pointer acceleration and button map, screen saver, font path, keyboard
// click, bell and auto repeat, the keyboard and modifier maps, and the
// logout confirmation and next session choices.
//
//     Dtsession*AccelNum:     3
//     Dtsession*KeySyms:      65307,0,...
//     Dtsession*ShutDownMode: 4

import DtsessionX11
import Foundation

/// The screen saver and lock resources (C smSaverRes); -1 when not set.
struct SaverResources {
    var cycleTimeout = -1
    var lockTimeout = -1
    var saverTimeout = -1
    var random = false
    var saverList = ""
}

/// What dtstyle has changed during the session (C smCust); set by the
/// messages that announce the _DT_SM_*_INFO properties.
struct CustomizedSettings: OptionSet {
    let rawValue: Int
    static let pointer = CustomizedSettings(rawValue: 1 << 0)
    static let screenSaver = CustomizedSettings(rawValue: 1 << 1)
    static let audio = CustomizedSettings(rawValue: 1 << 2)
    static let keyboard = CustomizedSettings(rawValue: 1 << 3)
    static let font = CustomizedSettings(rawValue: 1 << 4)
    static let preedit = CustomizedSettings(rawValue: 1 << 5)
    static let doubleClick = CustomizedSettings(rawValue: 1 << 6)
}

/// `DtSM_*` start and confirm values.
enum SessionState {
    static let currentStartState = 3
    static let homeStartState = 4
    static let askState = 5
    static let verboseMode = 1
    static let quietMode = 2
}

struct SessionSettings {
    static let resourceClass = "Dtsession"
    static let resourceName = "dtsession"

    // The resources, with their C defaults.
    var accelNum = -1, accelDenom = -1, threshold = -1
    var timeout = -1, interval = -1, preferBlank = 0, allowExp = 0
    var fontPath = ""
    var keyClickPercent = -1, bellPercent = -1, bellPitch = -1, bellDuration = -1
    var ledMask = 0
    var globalAutoRepeat = 2
    var autoRepeats = ""
    var buttonMap = ""
    var numKeyCode = 0, keySymsPerKeyCode = 0
    var keySyms = ""
    var maxKeyPerMod = 0
    var modMap = ""
    var didQuery = false
    /// ShutDownState: ask before logging out (`DtSM_VERBOSE_MODE`) or not.
    var confirmMode = 1
    /// ShutDownMode: the session the next login starts.
    var startState = SessionState.homeStartState

    // What was restored (C smToSet) and so is saved again.
    var pointerChange = false
    var pointerMapChange = false
    var screenSaverChange = false
    var audioChange = false
    var keyboardChange = false
    var pointerMap: [UInt8] = []
    /// The double click resource line dtstyle sends with the pointer data.
    var doubleClickLine = ""
    // The values the screen saver, audio and keyboard were last given.
    var saver = (timeout: 0, interval: 0, preferBlank: 0, allowExp: 0)
    var audio = (percent: 0, pitch: 0, duration: 0)
    var keyboard = (clickPercent: 0, globalAutoRepeat: 0)

    init() {}

    /// Reads the resources from `db` (into which dt.settings is merged).
    init(_ db: XResourceDatabase) {
        func integer(_ name: String, _ fallback: Int) -> Int {
            guard let text = db.string(Self.resourceName + "." + name,
                                       Self.resourceClass + "." + Self.className(name)) else { return fallback }
            return Int(atoi(text.trimmingCharacters(in: .whitespaces)))
        }
        func string(_ name: String) -> String {
            db.string(Self.resourceName + "." + name, Self.resourceClass + "." + Self.className(name)) ?? ""
        }
        accelNum = integer("accelNum", -1)
        accelDenom = integer("accelDenom", -1)
        threshold = integer("threshold", -1)
        timeout = integer("timeout", -1)
        interval = integer("interval", -1)
        preferBlank = integer("preferBlank", 0)
        allowExp = integer("allowExp", 0)
        fontPath = string("fontPath")
        keyClickPercent = integer("keyClickPercent", -1)
        bellPercent = integer("bellPercent", -1)
        bellPitch = integer("bellPitch", -1)
        bellDuration = integer("bellDuration", -1)
        ledMask = integer("ledMask", 0)
        globalAutoRepeat = integer("globalAutoRepeats", 2)
        autoRepeats = string("autoRepeats")
        buttonMap = string("buttonMap")
        numKeyCode = integer("numKeyCode", 0)
        keySymsPerKeyCode = integer("keySymsPerKeyCode", 0)
        keySyms = string("keySyms")
        maxKeyPerMod = integer("maxKeyPerMod", 0)
        modMap = string("modMap")
        if let text = db.string(Self.resourceName + ".didQuery", Self.resourceClass + ".DidQuery") {
            didQuery = XResourceDatabase.boolean(text) ?? false
        }
        confirmMode = integer("shutDownState", 1)
        startState = integer("shutDownMode", SessionState.homeStartState)
    }

    private static func className(_ name: String) -> String {
        name.prefix(1).uppercased() + name.dropFirst()
    }

    private static func list(_ text: String) -> [String] {
        text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
    }

    // MARK: - restore (`RestoreSettings`)

    /// Gives the server what the session saved. With `didQuery` set by a
    /// session saved with queryServerSettings, nothing is set unless this
    /// session queries too.
    mutating func apply(to display: OpaquePointer, querySettings: Bool, saverResources: SaverResources) {
        if confirmMode == SessionState.askState { confirmMode = SessionState.verboseMode }
        if didQuery && !querySettings { return }

        if accelNum > -1 || threshold > -1 {
            XChangePointerControl(display, 1, 1, Int32(accelNum), Int32(accelDenom), Int32(threshold))
            pointerChange = true
        }

        let s = saverResources
        if timeout > -1 || interval > -1 || s.saverTimeout > -1 || s.lockTimeout > -1 || s.cycleTimeout > -1 {
            saver.interval = s.cycleTimeout < 0 ? interval : s.cycleTimeout
            if s.saverTimeout > -1 || s.lockTimeout > -1 {
                if s.saverTimeout > -1 {
                    saver.timeout = (s.lockTimeout > -1 && s.lockTimeout < s.saverTimeout) ? s.lockTimeout : s.saverTimeout
                } else {
                    saver.timeout = s.lockTimeout
                }
            } else {
                saver.timeout = timeout
            }
            saver.preferBlank = preferBlank
            saver.allowExp = allowExp
            XSetScreenSaver(display, Int32(saver.timeout), Int32(saver.interval),
                            Int32(saver.preferBlank), Int32(saver.allowExp))
            screenSaverChange = timeout > -1 || interval > -1
        }

        let paths = Self.list(fontPath)
        if !paths.isEmpty {
            var cStrings = paths.map { strdup($0) }
            cStrings.withUnsafeMutableBufferPointer {
                _ = XSetFontPath(display, $0.baseAddress, Int32(paths.count))
            }
            cStrings.forEach { free($0) }
        }

        applyKeyboard(display)

        let buttons = Self.list(buttonMap).map { UInt8(truncatingIfNeeded: atoi($0)) }
        pointerMapChange = !buttons.isEmpty
        if !buttons.isEmpty {
            var map = buttons
            _ = XSetPointerMapping(display, &map, Int32(map.count))
            pointerMap = Array(buttons.prefix(5))
        }

        if numKeyCode > 0, keySymsPerKeyCode > 0 {
            var syms = Self.list(keySyms).map { KeySym(UInt(bitPattern: atol($0))) }
            let codes = syms.count / keySymsPerKeyCode
            if codes > 0 {
                var minimum: Int32 = 0, maximum: Int32 = 0
                XDisplayKeycodes(display, &minimum, &maximum)
                _ = XChangeKeyboardMapping(display, minimum, Int32(keySymsPerKeyCode), &syms, Int32(codes))
            }
        }

        let modifiers = Self.list(modMap)
        if !modifiers.isEmpty, maxKeyPerMod > 0 {
            var codes = (0..<(8 * maxKeyPerMod)).map { index -> KeyCode in
                guard index < modifiers.count else { return 0 }
                let sym = KeySym(UInt(bitPattern: atol(modifiers[index])))
                return sym == 0 ? 0 : XKeysymToKeycode(display, sym)
            }
            codes.withUnsafeMutableBufferPointer { buffer in
                var map = XModifierKeymap(max_keypermod: Int32(maxKeyPerMod), modifiermap: buffer.baseAddress)
                _ = XSetModifierMapping(display, &map)
            }
        }
    }

    private mutating func applyKeyboard(_ display: OpaquePointer) {
        guard keyClickPercent > -1 || bellPercent > -1 || bellPitch > -1 || bellDuration > -1 else {
            audioChange = false
            keyboardChange = false
            return
        }
        var control = XKeyboardControl()
        var mask: UInt = 0
        if bellPercent > -1 || bellPitch > -1 || bellDuration > -1 {
            control.bell_percent = Int32(bellPercent)
            control.bell_pitch = Int32(bellPitch)
            control.bell_duration = Int32(bellDuration)
            mask |= UInt(KBBellPercent | KBBellPitch | KBBellDuration)
            audioChange = true
            audio = (bellPercent, bellPitch, bellDuration)
        }
        if keyClickPercent > -1 || globalAutoRepeat != Int(AutoRepeatModeOn) {
            control.key_click_percent = Int32(keyClickPercent)
            mask |= UInt(KBKeyClickPercent)
            keyboardChange = true
            keyboard.clickPercent = keyClickPercent
        }
        let keys = Self.list(autoRepeats)
        if keys.isEmpty && (globalAutoRepeat == Int(AutoRepeatModeOff) || globalAutoRepeat == Int(AutoRepeatModeOn)) {
            keyboardChange = true
            control.auto_repeat_mode = Int32(globalAutoRepeat)
            mask |= UInt(KBAutoRepeatMode)
            XChangeKeyboardControl(display, mask, &control)
            keyboard.globalAutoRepeat = globalAutoRepeat
        } else if !keys.isEmpty {
            keyboardChange = true
            control.auto_repeat_mode = Int32(globalAutoRepeat)
            mask |= UInt(KBAutoRepeatMode)
            XChangeKeyboardControl(display, mask, &control)
            control.auto_repeat_mode = Int32(AutoRepeatModeOn)
            for key in keys {
                control.key = atoi(key)
                XChangeKeyboardControl(display, UInt(KBAutoRepeatMode | KBKey), &control)
            }
        } else if mask != 0 {
            XChangeKeyboardControl(display, mask, &control)
        }
    }

    // MARK: - save

    /// `QueryServerSettings`: everything the server has now.
    mutating func queried(from display: OpaquePointer, saveFontPath: Bool) -> String {
        var lines: [String] = []
        var number: Int32 = 0, denominator: Int32 = 0, limit: Int32 = 0
        XGetPointerControl(display, &number, &denominator, &limit)
        (accelNum, accelDenom, threshold) = (Int(number), Int(denominator), Int(limit))
        lines += pointerControlLines()

        var t: Int32 = 0, i: Int32 = 0, b: Int32 = 0, e: Int32 = 0
        XGetScreenSaver(display, &t, &i, &b, &e)
        saver = (Int(t), Int(i), Int(b), Int(e))
        lines += screenSaverLines()

        lines += fontPathLines(display, saveFontPath: saveFontPath)

        var state = XKeyboardState()
        XGetKeyboardControl(display, &state)
        keyClickPercent = Int(state.key_click_percent)
        bellPercent = Int(state.bell_percent)
        bellPitch = Int(state.bell_pitch)
        bellDuration = Int(state.bell_duration)
        ledMask = Int(state.led_mask)
        globalAutoRepeat = Int(state.global_auto_repeat)
        let repeats = withUnsafeBytes(of: state.auto_repeats) { Array($0) }
        lines += keyboardControlLines(autoRepeatBits: repeats)

        var buttons = [UInt8](repeating: 0, count: 256)
        let count = Int(XGetPointerMapping(display, &buttons, Int32(buttons.count)))
        lines += pointerMappingLines(Array(buttons.prefix(count)))

        var minimum: Int32 = 0, maximum: Int32 = 0
        XDisplayKeycodes(display, &minimum, &maximum)
        numKeyCode = Int(maximum - minimum)
        var perCode: Int32 = 0
        if let syms = XGetKeyboardMapping(display, KeyCode(minimum), Int32(numKeyCode), &perCode) {
            keySymsPerKeyCode = Int(perCode)
            let all = (0..<(numKeyCode * keySymsPerKeyCode)).map { String(Int(bitPattern: UInt(syms[$0]))) }
            XFree(syms)
            lines.append(Self.line("NumKeyCode", numKeyCode))
            lines.append(Self.line("KeySymsPerKeyCode", keySymsPerKeyCode))
            lines.append(Self.line("KeySyms", all.joined(separator: ",")))
        }
        if let map = XGetModifierMapping(display) {
            let perModifier = Int(map.pointee.max_keypermod)
            let syms = (0..<(8 * perModifier)).map { index -> String in
                let code = map.pointee.modifiermap[index]
                return String(Int(bitPattern: UInt(XkbKeycodeToKeysym(display, code, 0, 0))))
            }
            XFreeModifiermap(map)
            lines.append(Self.line("MaxKeyPerMod", perModifier))
            lines.append(Self.line("ModMap", syms.joined(separator: ",")))
        }
        lines += sessionLines()
        return Self.file(lines)
    }

    /// `SaveCustomizeSettings`: what was restored, updated with what dtstyle
    /// changed (its _DT_SM_*_INFO properties on the session window).
    mutating func customized(display: OpaquePointer, sessionWindow: Window,
                             changed: CustomizedSettings, saveFontPath: Bool) -> String {
        var lines: [String] = []
        if changed.contains(.pointer) {
            let atom = WindowProperty.atom(display, "_DT_SM_POINTER_INFO")
            if let text = WindowProperty.string(display, sessionWindow, atom) {
                // "%d %s %d %d %s": buttons, map "1_2_3", acceleration,
                // threshold, the double click resource.
                let fields = text.split(separator: " ", maxSplits: 4).map(String.init)
                if fields.count >= 4 {
                    let map = fields[1].split(separator: "_").map { UInt8(truncatingIfNeeded: atoi(String($0))) }
                    pointerMap = map
                    accelNum = Int(atoi(fields[2]))
                    threshold = Int(atoi(fields[3]))
                    accelDenom = 1
                    doubleClickLine = fields.count > 4 ? fields[4] + "\n" : ""
                    pointerChange = true
                    pointerMapChange = true
                }
            } else {
                pointerChange = false
                pointerMapChange = false
            }
        }
        if pointerChange { lines += pointerControlLines() }
        if pointerMapChange { lines += pointerMappingLines(pointerMap) }

        if screenSaverChange {
            if changed.contains(.screenSaver) {
                let atom = WindowProperty.atom(display, "_DT_SM_SCREEN_INFO")
                if let values = WindowProperty.cardinals(display, sessionWindow, atom, count: 5), values.count >= 5 {
                    saver = (Self.signed(values[1]), Self.signed(values[2]), Self.signed(values[3]), Self.signed(values[4]))
                    lines += screenSaverLines()
                }
                // A deleted property means the defaults again: nothing is written.
            } else {
                lines += screenSaverLines()
            }
        }

        if changed.contains(.audio) {
            let atom = WindowProperty.atom(display, "_DT_SM_AUDIO_INFO")
            if let values = WindowProperty.cardinals(display, sessionWindow, atom, count: 4), values.count >= 4 {
                audio = (Self.signed(values[1]), Self.signed(values[2]), Self.signed(values[3]))
                (bellPercent, bellPitch, bellDuration) = audio
                audioChange = true
            } else {
                audioChange = false
            }
        }
        if audioChange {
            lines.append(Self.line("BellPercent", bellPercent))
            lines.append(Self.line("BellPitch", bellPitch))
            lines.append(Self.line("BellDuration", bellDuration))
        }

        if changed.contains(.keyboard) {
            let atom = WindowProperty.atom(display, "_DT_SM_KEYBOARD_INFO")
            if let values = WindowProperty.cardinals(display, sessionWindow, atom, count: 3), values.count >= 3 {
                keyboard = (Self.signed(values[1]), Self.signed(values[2]))
                keyClickPercent = keyboard.clickPercent
                globalAutoRepeat = keyboard.globalAutoRepeat
                keyboardChange = true
            } else {
                keyboardChange = false
            }
        }
        if keyboardChange {
            lines.append(Self.line("KeyClickPercent", keyClickPercent))
            lines.append(Self.line("GlobalAutoRepeats", globalAutoRepeat))
        }

        lines += fontPathLines(display, saveFontPath: saveFontPath)
        lines += sessionLines()
        return Self.file(lines)
    }

    /// Writes the settings file; false when it cannot be written.
    static func write(_ text: String, to path: String) -> Bool {
        FileManager.default.createFile(atPath: path, contents: Data(text.utf8))
    }

    // MARK: - lines (`Print*`)

    private static func line(_ className: String, _ value: Int) -> String {
        line(className, String(value))
    }

    private static func line(_ className: String, _ value: String) -> String {
        "\(resourceClass)*\(className):\t\(value)"
    }

    private static func file(_ lines: [String]) -> String {
        lines.isEmpty ? "" : lines.joined(separator: "\n") + "\n"
    }

    private static func signed(_ value: UInt) -> Int {
        Int(Int32(truncatingIfNeeded: value))
    }

    private func pointerControlLines() -> [String] {
        [Self.line("AccelNum", accelNum), Self.line("AccelDenom", accelDenom), Self.line("Threshold", threshold)]
    }

    private func screenSaverLines() -> [String] {
        [Self.line("Timeout", saver.timeout), Self.line("Interval", saver.interval),
         Self.line("PreferBlank", saver.preferBlank), Self.line("AllowExp", saver.allowExp)]
    }

    private func sessionLines() -> [String] {
        [Self.line("ShutDownState", confirmMode), Self.line("ShutDownMode", startState)]
    }

    private func pointerMappingLines(_ map: [UInt8]) -> [String] {
        map.isEmpty ? [] : [Self.line("ButtonMap", map.map { String($0) }.joined(separator: ","))]
    }

    /// Only with saveFontPath, as in C.
    private func fontPathLines(_ display: OpaquePointer, saveFontPath: Bool) -> [String] {
        guard saveFontPath else { return [] }
        var count: Int32 = 0
        guard let paths = XGetFontPath(display, &count) else { return [] }
        defer { XFreeFontPath(paths) }
        let list = (0..<Int(count)).compactMap { paths[$0].map { String(cString: $0) } }
        return list.isEmpty ? [] : [Self.line("FontPath", list.joined(separator: ","))]
    }

    /// The keys with auto repeat are listed only when it is not on for all.
    private func keyboardControlLines(autoRepeatBits: [UInt8]) -> [String] {
        var keys: [String] = []
        if globalAutoRepeat != Int(AutoRepeatModeOn) {
            for (index, byte) in autoRepeatBits.prefix(32).enumerated() {
                for bit in 0..<8 where byte & (1 << bit) != 0 { keys.append(String(index * 8 + bit)) }
            }
        }
        return [Self.line("KeyClickPercent", keyClickPercent), Self.line("BellPercent", bellPercent),
                Self.line("BellPitch", bellPitch), Self.line("BellDuration", bellDuration),
                Self.line("LedMask", ledMask), Self.line("GlobalAutoRepeats", globalAutoRepeat),
                Self.line("AutoRepeats", keys.joined(separator: ","))]
    }
}
