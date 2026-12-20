// The session's own state and its restore and save steps (C smGD, smRes,
// smSettings; SmMain.c start up order; SmRestore.c RestoreState;
// SmSave.c SetupSaveState/CompleteSave).

import DtSvcCore
import DtsessionX11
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

/// What the supervisor needs to start a restored client.
struct ClientLaunch {
    var arguments: [String]
    var workingDirectory: String?
    var environment: [String]
    var clientID: String?
    var screen: Int
    var host: String?
}

final class SessionManager {
    let display: OpaquePointer
    private(set) var paths: SessionPaths
    private(set) var resources = SessionResourceValues()
    private(set) var settings = SessionSettings()
    /// What dtstyle changed (C smCust); set by the session messages.
    var customized: CustomizedSettings = []
    /// The window dtstyle puts its _DT_SM_*_INFO properties on.
    var sessionWindow: Window = 0
    /// Set by dtstyle's "save to home" request (C smGD.homeSave).
    var homeSave = false

    /// The MIT-SCREEN-SAVER extension is there: the saver resources are
    /// "extension.<name>" and the screen locks on its timeout.
    private(set) var screenSaverExtension = false
    private var saveToHome = false
    private var saveInProgress = false
    private var saveSkipped = false

    /// Opens the session's own connection and chooses the session
    /// (`SetRestorePath`). nil when the display cannot be opened.
    init?(displayName: String, sessionOption: String?, noRestore: Bool) {
        guard let display = XOpenDisplay(displayName) else { return nil }
        self.display = display
        paths = SessionPaths.restore(display: display, option: sessionOption, noRestore: noRestore)
    }

    deinit { XCloseDisplay(display) }

    var sessionType: SessionType { paths.type }
    var startState: Int { settings.startState }
    var confirmMode: Int { settings.confirmMode }

    // MARK: - start up

    /// `RestoreResources`, then (with the display's database read again)
    /// `RestorePreferences` and the session resources. Before the colour
    /// server and any client.
    func restoreResources() {
        SessionResources.restore(resourcePath: paths.resourcePath)
        SessionResources.restorePreferences(display, file: paths.resourcePath)
        var eventBase: Int32 = 0, errorBase: Int32 = 0, opcode: Int32 = 0
        screenSaverExtension = XQueryExtension(display, "MIT-SCREEN-SAVER", &opcode, &eventBase, &errorBase) != 0
        resources = SessionResourceValues(XResourceDatabase(display: display), screenSaverExtension: screenSaverExtension)
    }

    /// `RestoreIndependentResources` and the first half of `RestoreState`:
    /// the server settings and the restore mode property. Settings come
    /// from dt.settings merged over the resources.
    func restoreSettings() {
        SessionResources.restoreIndependent(display, paths: paths,
                                            sessionLanguage: resources.sessionLanguage,
                                            displayResolution: resources.displayResolution)
        let db = XResourceDatabase(display: display)
        if !paths.settingPath.isEmpty, access(paths.settingPath, F_OK) == 0, !db.mergeFile(paths.settingPath) {
            fputs("dtsession-swift: invalid client settings file; no settings restored\n", stderr)
        }
        settings = SessionSettings(db)
        settings.apply(to: display, querySettings: resources.querySettings, saverResources: resources.saver)
        settings.startState = paths.type == .home ? SessionState.homeStartState : SessionState.currentStartState

        let atom = WindowProperty.atom(display, "_DT_RESTORE_MODE")
        WindowProperty.setString(display, XRootWindow(display, 0), atom, paths.restoreSession)
        XFlush(display)
    }

    /// The clients of the restored session, in C's order: for dtsession.db
    /// the XSMP clients then the proxy clients; for dt.session and
    /// sys.session the dtsmcmd lines (their hints go to dtwm through
    /// _DT_SESSION_HINTS first). Remote (-host) commands are reported and
    /// skipped: there is no command invoker yet.
    func restoredClients() -> [ClientLaunch] {
        let path = paths.clientPath
        guard !path.isEmpty else { return [] }
        if (path as NSString).lastPathComponent == SessionFiles.clientDatabase {
            guard let contents = SessionDatabase.read(path) else {
                fputs("dtsession-swift: the client database \(path) cannot be opened\n", stderr)
                return []
            }
            var result: [ClientLaunch] = []
            for record in contents.xsmpClients where SessionDatabase.isRestartable(record, database: path) {
                result.append(ClientLaunch(arguments: record.restartCommand ?? [],
                                           workingDirectory: record.workingDirectory,
                                           environment: withoutIgnored(record.environment ?? []),
                                           clientID: record.clientID.isEmpty ? nil : record.clientID,
                                           screen: record.screenNumber, host: record.clientHost))
            }
            for (index, record) in contents.proxyClients.enumerated()
            where SessionDatabase.isRestartable(record, index: index, database: path) {
                result.append(ClientLaunch(arguments: record.command ?? [], workingDirectory: nil,
                                           environment: [], clientID: nil,
                                           screen: record.screenNumber, host: record.clientHost))
            }
            return result
        }
        let screens = Int(XScreenCount(display))
        guard let legacy = LegacySession.read(path, screens: screens, defaultScreen: Int(XDefaultScreen(display))) else {
            fputs("dtsession-swift: cannot open \(path)\n", stderr)
            return []
        }
        let hintsAtom = WindowProperty.atom(display, "_DT_SESSION_HINTS")
        for (screen, hints) in legacy.hints where !hints.isEmpty {
            WindowProperty.setBytes(display, XRootWindow(display, Int32(screen)), hintsAtom,
                                    LegacySession.hintsProperty(hints))
        }
        XSync(display, 0)
        for remote in legacy.remoteCommands {
            fputs("dtsession-swift: remote client '\(remote.command)' on \(remote.host) is not restored\n", stderr)
        }
        return legacy.commands.map {
            ClientLaunch(arguments: $0.arguments, workingDirectory: nil, environment: [],
                         clientID: nil, screen: $0.screen, host: nil)
        }
    }

    private func withoutIgnored(_ environment: [String]) -> [String] {
        guard !resources.ignoreEnvironment.isEmpty else { return environment }
        return environment.filter { entry in
            let name = entry.split(separator: "=", maxSplits: 1).first.map(String.init) ?? entry
            return !resources.ignoreEnvironment.contains(name)
        }
    }

    // MARK: - saving

    /// Before the XSMP clients are told to save (SmXSMP.c, then
    /// `SetupSaveState`): picks where the session goes and tells clients
    /// through _DT_SAVE_MODE. False when there is nothing to prepare: a
    /// home session that ends and is to come back as home keeps its files.
    @discardableResult
    func prepareSave(shutdown: Bool) -> Bool {
        saveInProgress = true
        saveSkipped = false
        let toHome: Bool
        let mode: Int
        if homeSave || (paths.type == .home && startState == SessionState.homeStartState) {
            if shutdown {
                saveSkipped = true
                return false
            }
            (toHome, mode) = (true, SessionState.homeStartState)
        } else if paths.type == .current || paths.type == .defaultSession {
            (toHome, mode) = (false, SessionState.currentStartState)
        } else {
            (toHome, mode) = (false, SessionState.homeStartState)
        }
        saveToHome = toHome
        let leavingHome = mode == SessionState.homeStartState && !toHome && startState == SessionState.homeStartState
        guard paths.prepareSave(display: display, toHome: toHome, leavingHome: leavingHome) else { return false }

        let atom = WindowProperty.atom(display, "_DT_SAVE_MODE")
        WindowProperty.setString(display, XRootWindow(display, 0), atom,
                                 toHome ? SessionFiles.home : SessionFiles.current)
        XFlush(display)
        return true
    }

    /// A cancelled shutdown puts the directories back (`UndoSetSavePath`).
    func cancelSave() {
        guard saveInProgress else { return }
        saveInProgress = false
        paths.undoSave()
        XDeleteProperty(display, XRootWindow(display, 0), WindowProperty.atom(display, "_DT_SAVE_MODE"))
        XFlush(display)
    }

    /// `CompleteSave`, once the XSMP clients have saved: the client
    /// database, the settings, the resources, then the old backups.
    func completeSave(clients: [XSMPClientSnapshot], proxyClients: [SessionDatabase.ProxyRecord] = [],
                      screens: [String: Int] = [:], shutdown: Bool, runDiscardCommands: (String) -> Void) {
        defer { saveInProgress = false }
        if saveSkipped || (paths.type == .home && shutdown && startState == SessionState.homeStartState) { return }
        guard !paths.clientPath.isEmpty else { return }

        let databasePath = (paths.clientPath as NSString).deletingLastPathComponent + "/" + SessionFiles.clientDatabase
        guard SessionDatabase.write(databasePath, xsmpClients: SessionDatabase.records(for: clients, screens: screens),
                                    proxyClients: proxyClients) else { return }

        settings.doubleClickLine = ""
        let text = resources.querySettings
            ? settings.queried(from: display, saveFontPath: resources.saveFontPath)
            : settings.customized(display: display, sessionWindow: sessionWindow,
                                  changed: customized, saveFontPath: resources.saveFontPath)
        if !SessionSettings.write(text, to: paths.settingPath) {
            fputs("dtsession-swift: cannot write \(paths.settingPath)\n", stderr)
        }
        if !SessionResources.output(display, paths: paths, sessionWindow: sessionWindow,
                                    changed: customized, doubleClickLine: settings.doubleClickLine) {
            fputs("dtsession-swift: cannot write \(paths.resourcePath)\n", stderr)
            return
        }
        XDeleteProperty(display, XRootWindow(display, 0), WindowProperty.atom(display, "_DT_SAVE_MODE"))
        XFlush(display)
        paths.pruneBackups(keep: resources.numSessionsBackedup, shuttingDown: shutdown,
                           startsHomeNext: startState == SessionState.homeStartState,
                           runDiscardCommands: runDiscardCommands)
    }

    /// The DiscardCommand properties of a saved database (`ExecuteDiscardCommands`).
    static func discardCommands(in database: String) -> [ClientLaunch] {
        guard let contents = SessionDatabase.read(database) else {
            fputs("dtsession-swift: \(database) cannot be opened; its DiscardCommand properties are not run\n", stderr)
            return []
        }
        return contents.xsmpClients.compactMap { record in
            guard let command = record.discardCommand, command.first?.isEmpty == false else { return nil }
            return ClientLaunch(arguments: command, workingDirectory: record.workingDirectory,
                                environment: record.environment ?? [], clientID: nil,
                                screen: record.screenNumber, host: record.clientHost)
        }
    }

    // MARK: - what dtstyle and dtwm see and change (SmCommun.c)

    /// The _DT_SM_STATE_INFO dtstyle reads (`RestoreState`).
    var stateInfo: SessionStateInfo {
        var state = SessionStateInfo()
        state.startState = settings.startState
        state.confirmMode = settings.confirmMode
        state.compatMode = paths.compatibilityMode
        state.sendSettings = !resources.querySettings
        state.lockOnTimeoutStatus = screenSaverExtension
        state.cycleTimeout = resources.saver.cycleTimeout
        state.lockTimeout = resources.saver.lockTimeout
        state.saverTimeout = resources.saver.saverTimeout
        state.random = resources.saver.random
        state.displaySpecific = paths.displaySpecific
        return state
    }

    var saverList: String { resources.saver.saverList }

    private var extensionSpec: String { screenSaverExtension ? "extension." : "" }

    /// `ProcessPropertyNotify`: dtstyle has put new settings on the window.
    func settingsChanged(_ which: CustomizedSettings) {
        customized.formUnion(which)
        if which.contains(.screenSaver) { settings.screenSaverChange = true }
        if which.contains(.audio) { settings.audioChange = true }
        if which.contains(.keyboard) { settings.keyboardChange = true }
        if which.contains(.pointer) {
            settings.pointerChange = true
            settings.pointerMapChange = true
        }
    }

    /// `RestoreDefaults`: the setting is not saved any more.
    func restoreDefault(_ which: CustomizedSettings) {
        if which.contains(.screenSaver) { settings.screenSaverChange = false }
        if which.contains(.audio) { settings.audioChange = false }
        if which.contains(.keyboard) { settings.keyboardChange = false }
        if which.contains(.pointer) {
            settings.pointerChange = false
            settings.pointerMapChange = false
        }
    }

    /// _DT_SM_STATE_INFO changed: the start state and confirmation, and the
    /// saver timeouts, which also become resources (in minutes).
    func stateChanged(_ state: SessionStateInfo, flags: SessionStateInfo.Flags) {
        if flags.contains(.start) { settings.startState = state.startState }
        if flags.contains(.confirm) { settings.confirmMode = state.confirmMode }
        var lines = ""
        if flags.contains(.cycleTimeout) {
            resources.saver.cycleTimeout = state.cycleTimeout
            lines += "dtsession*\(extensionSpec)cycleTimeout: \(state.cycleTimeout / 60)\n"
        }
        if flags.contains(.lockTimeout) {
            resources.saver.lockTimeout = state.lockTimeout
            lines += "dtsession*\(extensionSpec)lockTimeout: \(state.lockTimeout / 60)\n"
        }
        if flags.contains(.saverTimeout) {
            resources.saver.saverTimeout = state.saverTimeout
            lines += "dtsession*\(extensionSpec)saverTimeout: \(state.saverTimeout / 60)\n"
        }
        if flags.contains(.random) {
            resources.saver.random = state.random
            lines += "dtsession*\(extensionSpec)random: \(state.random ? "True" : "False")\n"
        }
        if !lines.isEmpty { addToResourceManager(display, lines) }
    }

    /// _DT_SM_SAVER_INFO changed.
    func saverListChanged(_ list: String) {
        resources.saver.saverList = list
        addToResourceManager(display, "dtsession*\(extensionSpec)saverList: \(list)\n")
    }

    /// Save_Session may change how many backups are kept.
    func setNumberOfBackups(_ count: Int) {
        if count > 0 { resources.numSessionsBackedup = count }
    }

    /// dtstyle's "save as home session" runs with its start state and
    /// confirmation; `withHomeSave` restores them afterwards.
    func withHomeSave<T>(startState: Int, confirmMode: Int, _ body: () -> T) -> T {
        let (oldStart, oldConfirm) = (settings.startState, settings.confirmMode)
        settings.startState = startState
        settings.confirmMode = confirmMode
        homeSave = true
        defer {
            homeSave = false
            settings.startState = oldStart
            settings.confirmMode = oldConfirm
        }
        return body()
    }

    /// `ReloadResources`.
    func reloadResources() {
        SessionResources.reload(display)
    }
}
