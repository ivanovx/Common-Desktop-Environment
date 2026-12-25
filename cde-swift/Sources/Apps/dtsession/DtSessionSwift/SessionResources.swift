// Loading and saving the session's X resources (C SmRestore.c
// RestoreResources/RestorePreferences/ReloadResources/
// RestoreIndependentResources, SmSave.c OutputResource), with the
// dtsession_res script folded in.

import DtSvcCore
import DtsessionX11
import Foundation

enum SessionResources {
    enum XrdbMode: String {
        case load = "-load"
        case merge = "-merge"
    }

    /// `dtsession_res`: the system resources (sys.resources for LANG, else
    /// for C, then the /etc copy), ~/.Xdefaults and `files`, preceded by
    /// "dtsession_res*files:", go through `xrdb -quiet <mode> -DDISPLAY_<n>`.
    @discardableResult
    static func load(_ mode: XrdbMode, system: Bool, xdefaults: Bool, files: [String] = []) -> Bool {
        var sources: [String] = []
        let lang = ProcessInfo.processInfo.environment["LANG"] ?? ""
        if system {
            let factory = CDEPaths.installation + "/config/" + lang + "/sys.resources"
            let factoryC = CDEPaths.installation + "/config/C/sys.resources"
            if !lang.isEmpty, access(factory, R_OK) == 0 {
                sources.append(factory)
            } else if access(factoryC, R_OK) == 0 {
                sources.append(factoryC)
            }
            let custom = CDEPaths.configuration + "/config/" + lang + "/sys.resources"
            if !lang.isEmpty, access(custom, R_OK) == 0 { sources.append(custom) }
        }
        if xdefaults {
            let path = userHomeDirectory().path + "/.Xdefaults"
            if access(path, R_OK) == 0 { sources.append(path) }
        }
        sources += files.filter { access($0, R_OK) == 0 }

        var input = Data("dtsession_res*files: \(sources.joined(separator: " "))\n".utf8)
        for source in sources {
            if let data = FileManager.default.contents(atPath: source) {
                input.append(data)
                if data.last != 10 { input.append(10) }
            }
        }
        guard let xrdb = executablePath("xrdb") else {
            fputs("dtsession-swift: xrdb was not found; the session resources were not loaded\n", stderr)
            return false
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: xrdb)
        process.arguments = ["-quiet", mode.rawValue, "-DDISPLAY_" + displayDefine()]
        let pipe = Pipe()
        process.standardInput = pipe
        do {
            try process.run()
        } catch {
            fputs("dtsession-swift: could not run xrdb: \(error)\n", stderr)
            return false
        }
        pipe.fileHandleForWriting.write(input)
        try? pipe.fileHandleForWriting.close()
        process.waitUntilExit()
        return process.terminationStatus == 0
    }

    /// `${DISPLAY##:}` without the screen, ":" and "." made "_".
    private static func displayDefine() -> String {
        var display = ProcessInfo.processInfo.environment["DISPLAY"] ?? ""
        if display.hasPrefix(":") { display.removeFirst() }
        if let dot = display.lastIndex(of: ".") { display = String(display[..<dot]) }
        return String(display.map { $0 == ":" || $0 == "." ? "_" : $0 })
    }

    /// `RestoreResources(-load -system -xdefaults [-file dt.resources])`
    /// at start up, before the displays' databases are read.
    static func restore(resourcePath: String) {
        load(.load, system: true, xdefaults: true, files: resourcePath.isEmpty ? [] : [resourcePath])
    }

    /// `RestorePreferences(file)`: the saved dt.resources become the
    /// session's preferences (_DT_SM_PREFERENCES).
    static func restorePreferences(_ display: OpaquePointer, file: String) {
        guard !file.isEmpty, access(file, R_OK) == 0,
              let data = FileManager.default.contents(atPath: file) else { return }
        addResourceString(display, String(decoding: data, as: UTF8.self), .preferences)
    }

    /// `ReloadResources`: the system resources again, then the preferences
    /// over them.
    static func reload(_ display: OpaquePointer) {
        load(.load, system: true, xdefaults: true)
        let preferences = readResourceProperty(display, .preferences)
        if !preferences.isEmpty { addResourceString(display, preferences, .resourceManager) }
    }

    // MARK: - language and resolution (`RestoreIndependentResources`)

    static let highResolution = 3583
    static let mediumResolution = 3150
    static let lowResolution = 1

    /// The display's vertical resolution in dots per metre.
    static func resolution(_ display: OpaquePointer) -> Double {
        let height = Double(XDisplayHeight(display, 0))
        let millimetres = Double(XDisplayHeightMM(display, 0))
        return millimetres > 0 ? height / millimetres * 1000 : 0
    }

    private static func resolutionClass(_ value: Double) -> (Int, String) {
        if value < Double(mediumResolution) { return (lowResolution, "l") }
        return value >= Double(highResolution) ? (highResolution, "h") : (mediumResolution, "m")
    }

    private static let fontTypes = ["*systemFont", "*userFont", "*FontList", "*buttonFontList",
                                    "*labelFontList", "*textFontList", "*XmText*FontList",
                                    "*XmTextField*FontList", "*DtEditor*textFontList", "*Font", "*FontSet"]
    private static let fontClasses = ["*SystemFont", "*UserFont", "*FontList", "*ButtonFontList",
                                      "*LabelFontList", "*TextFontList", "*XmText*FontList",
                                      "*XmTextField*FontList", "*DtEditor*textFontList", "*Font", "*FontSet"]

    /// When the session was saved for another language or display
    /// resolution, the fonts saved for this one (dt.font.<l|m|h> under
    /// <session>.font/<LANG>), else the system sys.font, are merged in, and
    /// their font resources become preferences.
    static func restoreIndependent(_ display: OpaquePointer, paths: SessionPaths,
                                   sessionLanguage: String, displayResolution: Int) {
        guard !sessionLanguage.isEmpty || displayResolution != 0 else { return }
        let lang = ProcessInfo.processInfo.environment["LANG"] ?? ""
        let (now, extensionLetter) = resolutionClass(resolution(display))
        let (saved, _) = resolutionClass(Double(displayResolution))
        guard lang != sessionLanguage || now != saved else { return }

        let fontDirectory = paths.type == .home ? "home.font" : "current.font"
        var file: String? = paths.savePath + "/" + fontDirectory + "/" + lang + "/dt.font." + extensionLetter
        if access(file!, F_OK) != 0 {
            file = CDEPaths.qualify((lang.isEmpty ? "" : "/" + lang) + "/sys.font")
            if file == nil, !lang.isEmpty, lang != "C" { file = CDEPaths.qualify("/C/sys.font") }
        }
        guard let file else { return }
        load(.merge, system: false, xdefaults: false, files: [file])

        let db = XResourceDatabase(display: display)
        for (type, className) in zip(fontTypes, fontClasses) {
            if let value = db.string(type, className) {
                addResourceString(display, "\(type): \(value)\n", .preferences)
            }
        }
    }

    // MARK: - saving (`OutputResource`)

    /// Adds the language, the resolution and what dtstyle changed (fonts,
    /// input method, double click) to the resources, then writes the
    /// preferences to dt.resources. C forgot the "*" and ": " around
    /// displayResolution and wrote "dtsessiondisplayResolution<n>"; the
    /// resource is written so that it can be read back here.
    static func output(_ display: OpaquePointer, paths: SessionPaths, sessionWindow: Window,
                       changed: CustomizedSettings, doubleClickLine: String) -> Bool {
        let lang = ProcessInfo.processInfo.environment["LANG"] ?? ""
        let resolution = Int(resolution(display))
        var text = lang.isEmpty
            ? "\(SessionSettings.resourceName)*sessionLanguage:   \n"
            : "\(SessionSettings.resourceName)*sessionLanguage: \(lang)\n"
        text += "\(SessionSettings.resourceName)*displayResolution: \(resolution)\n"
        addToResourceManager(display, text)

        if changed.contains(.font) {
            let atom = WindowProperty.atom(display, "_DT_SM_FONT_INFO")
            if let fonts = WindowProperty.string(display, sessionWindow, atom) {
                if let directory = fontSaveDirectory(paths: paths, lang: lang) {
                    let letter = resolutionClass(Double(resolution)).1
                    _ = FileManager.default.createFile(atPath: directory + "/dt.font." + letter,
                                                       contents: Data(normalized(fonts).utf8))
                }
                addToResourceManager(display, fonts)
            }
        }
        if changed.contains(.preedit) {
            let atom = WindowProperty.atom(display, "_DT_SM_PREEDIT_INFO")
            if let preedit = WindowProperty.string(display, sessionWindow, atom) {
                addToResourceManager(display, preedit)
            }
        }
        if changed.contains(.doubleClick), !doubleClickLine.isEmpty {
            addToResourceManager(display, doubleClickLine)
        }

        guard !paths.resourcePath.isEmpty else { return false }
        let preferences = normalized(readResourceProperty(display, .preferences))
        return FileManager.default.createFile(atPath: paths.resourcePath, contents: Data(preferences.utf8))
    }

    /// The text as XrmPutFileDatabase would write it: one "tag:\tvalue"
    /// entry per line.
    private static func normalized(_ text: String) -> String {
        ResourceEntries(text).merged(over: ResourceEntries(""))
    }

    /// `SetFontSavePath`: <savePath>/<session>.font/<LANG>, made 0755.
    private static func fontSaveDirectory(paths: SessionPaths, lang: String) -> String? {
        let base = paths.savePath + "/" + (paths.type == .current ? "current.font" : "home.font")
        let directory = base + "/" + lang
        for path in [base, directory] where access(path, F_OK) != 0 {
            guard mkdir(path, 0o755) == 0 else {
                fputs("dtsession-swift: cannot create \(path)\n", stderr)
                return nil
            }
        }
        return directory
    }
}
