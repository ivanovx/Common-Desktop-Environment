import DtSvcCore
import CX11
import Foundation

/// The dtsession resources (C smRes), read after the resources are loaded.
struct SessionResourceValues {
    var wmStartupCommand: String?
    var querySettings = false
    var passwordTimeout = 10
    var sessionVersion: String?
    var displayResolution = 0
    var sessionLanguage = ""
    var waitClientTimeout = 20
    var waitWmTimeout = 60
    var useMessaging = true
    var saveFontPath = false
    var saveYourselfTimeout = 5
    var numSessionsBackedup = 2
    /// Variables not given back to restarted clients.
    var ignoreEnvironment: [String] = []
    var saver = SaverResources()

    init() {}

    init(_ db: XResourceDatabase, screenSaverExtension: Bool) {
        func string(_ name: String) -> String? {
            db.string("dtsession." + name, "Dtsession." + name.prefix(1).uppercased() + name.dropFirst())
        }
        func integer(_ name: String, _ fallback: Int) -> Int {
            string(name).map { Int(atoi($0)) } ?? fallback
        }
        func boolean(_ name: String, _ fallback: Bool) -> Bool {
            string(name).flatMap(XResourceDatabase.boolean) ?? fallback
        }
        wmStartupCommand = string("wmStartupCommand")
        querySettings = boolean("queryServerSettings", false)
        passwordTimeout = integer("passwordTimeout", 10)
        sessionVersion = string("sessionVersion")
        displayResolution = integer("displayResolution", 0)
        sessionLanguage = string("sessionLanguage") ?? ""
        waitClientTimeout = integer("waitClientTimeout", 20)
        waitWmTimeout = integer("waitWmTimeout", 60)
        useMessaging = boolean("useMessaging", true)
        saveFontPath = boolean("saveFontPath", false)
        saveYourselfTimeout = integer("saveYourselfTimeout", 5)
        numSessionsBackedup = integer("numSessionsBackedup", 2)
        ignoreEnvironment = (string("ignoreEnvironment") ?? "")
            .split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        // With the screen saver extension they are "extension.<name>".
        let prefix = screenSaverExtension ? "extension." : ""
        let classPrefix = screenSaverExtension ? "Extension." : ""
        func saverString(_ name: String) -> String? {
            db.string("dtsession." + prefix + name,
                      "Dtsession." + classPrefix + name.prefix(1).uppercased() + name.dropFirst())
        }
        saver.cycleTimeout = saverString("cycleTimeout").map { Int(atoi($0)) } ?? -1
        saver.lockTimeout = saverString("lockTimeout").map { Int(atoi($0)) } ?? -1
        saver.saverTimeout = saverString("saverTimeout").map { Int(atoi($0)) } ?? -1
        saver.random = saverString("random").flatMap(XResourceDatabase.boolean) ?? false
        saver.saverList = saverString("saverList") ?? ""
    }
}
