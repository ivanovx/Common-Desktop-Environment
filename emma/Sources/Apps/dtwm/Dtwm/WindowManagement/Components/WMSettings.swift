import CX11
import DtwmCore
import Foundation
import MotifX11

/// What the window manager is told from outside for one screen: the X
/// resources, the command line and `.mwmrc`. Read once, when it starts.
struct WMSettings {
    /// "dtwm" or "mwm".
    let applicationIdentity: String
    let resources: MwmResources
    let configuration: MwmConfiguration
    private let applicationName: String?
    /// The server's, the files' and the command line's resources together.
    private let database: ResourceDatabase

    init(display: OpaquePointer, screen: Int32, options: WMCommandLineOptions, applicationIdentity: String) throws {
        self.applicationIdentity = applicationIdentity
        applicationName = options.instanceName
        let environment = ProcessInfo.processInfo.environment
        var database = Self.readDatabase(display: display, screen: screen, options: options,
                                         applicationIdentity: applicationIdentity, environment: environment)
        database.merge(ResourceDatabase(options.commandLineResources.joined(separator: "\n"), source: "-xrm"))
        self.database = database

        func resources(screenName: String?) -> MwmResources {
            Self.resources(from: database, screen: screen, screenName: screenName, client: nil,
                           applicationName: options.instanceName, applicationIdentity: applicationIdentity)
        }
        let index = Int(screen)
        let givenName = options.screenNames.flatMap { $0.indices.contains(index) ? $0[index] : $0.first }
        var found = resources(screenName: givenName)
        // The resources can name the screen, and then there may be more for it.
        if givenName == nil, let name = found.screenNames[index] { found = resources(screenName: name) }
        self.resources = found
        configuration = try Self.loadConfiguration(for: found, environment: environment,
                                                   applicationIdentity: applicationIdentity)
    }

    /// The resources for the windows of one program.
    func resources(instance: String, className: String, screen: Int32) -> MwmResources {
        Self.resources(from: database, screen: screen, screenName: resources.screenNames[Int(screen)],
                       client: (instance, className), applicationName: applicationName,
                       applicationIdentity: applicationIdentity)
    }

    private static func resources(
        from database: ResourceDatabase, screen: Int32, screenName: String?,
        client: (instance: String, className: String)?, applicationName: String?, applicationIdentity: String
    ) -> MwmResources {
        var resources = MwmResources()
        resources.merge(environment: ProcessInfo.processInfo.environment)
        resources.merge(database, screen: Int(screen), screenName: screenName, client: client,
                        applicationName: applicationName, applicationIdentity: applicationIdentity)
        return resources
    }

    private static func readDatabase(
        display: OpaquePointer, screen: Int32, options: WMCommandLineOptions, applicationIdentity: String,
        environment: [String: String]
    ) -> ResourceDatabase {
        var environment = environment
        if let language = options.language { environment["LC_ALL"] = language }
        return ResourceDatabase(MwmResourceSourceLoader.load(
            applicationIdentity: applicationIdentity,
            applicationName: options.instanceName,
            serverDatabase: XResourceManagerString(display).map { String(cString: $0) } ?? "",
            screenDatabase: XScreenResourceString(XScreenOfDisplay(display, screen)).map { String(cString: $0) } ?? "",
            environment: environment,
            hostName: options.displayName.flatMap { name in
                let host = name.split(separator: ":", maxSplits: 1).first.map(String.init) ?? ""
                return host.isEmpty || host == "unix" ? nil : host
            } ?? ProcessInfo.processInfo.hostName
        ))
    }

    /// `.mwmrc` or its system version, with the bindings the resources name.
    private static func loadConfiguration(
        for resources: MwmResources, environment: [String: String], applicationIdentity: String
    ) throws -> MwmConfiguration {
        let userFile = resources.configFile ?? environment["MWMRC"] ?? environment["HOME"].map { "\($0)/.mwmrc" }
        return try MwmConfiguration.load(
            userFile: userFile.map { URL(fileURLWithPath: $0) },
            systemFiles: systemConfigurationFiles(environment: environment, applicationIdentity: applicationIdentity),
            implementation: applicationIdentity == "mwm" ? .mwm : .dtwm
        )
        .selecting(
            keyBindings: resources.keyBindings,
            buttonBindings: resources.buttonBindings,
            windowMenu: resources.windowMenu
        )
    }

    private static func systemConfigurationFiles(
        environment: [String: String], applicationIdentity: String
    ) -> [URL] {
        let prefix = environment["EDS_INSTALLATION_TOP"] ?? "/usr/dt"
        let roots = (environment["DT_CONFIG_PATH"] ?? "\(prefix)/config /etc/dt/config")
            .split(whereSeparator: \.isWhitespace)
            .map(String.init)
        let locale = environment["LC_ALL"] ?? environment["LC_MESSAGES"] ?? environment["LANG"] ?? "C"
        var locales = ["C"]
        var normalized = locale
        if let modifier = normalized.firstIndex(of: "@") {
            normalized = String(normalized[..<modifier])
        }
        if let encoding = normalized.firstIndex(of: ".") {
            normalized = String(normalized[..<encoding])
        }
        let localeParts = normalized.split(separator: "_")
        if localeParts.count > 1 { locales.append(String(localeParts[0])) }
        if normalized != "C", normalized != "POSIX" { locales.append(normalized) }
        var seen = Set<String>()
        locales = locales.filter { seen.insert($0).inserted }

        let filenames = applicationIdentity == "mwm"
            ? ["sys.mwmrc", "sys.dtwmrc"]
            : ["sys.dtwmrc", "sys.mwmrc"]
        var paths = ["/etc/X11/mwm/system.mwmrc"]
        for root in roots {
            let candidates = [root] + locales.map { "\(root)/\($0)" }
            for directory in candidates {
                if let path = filenames
                    .map({ "\(directory)/\($0)" })
                    .first(where: { FileManager.default.fileExists(atPath: $0) }) {
                    paths.append(path)
                }
            }
        }
        return paths.map(URL.init(fileURLWithPath:))
    }

    /// dtlite: the programs of the desktop come before others of the same name.
    func prependDesktopPrograms() {
        let environment = ProcessInfo.processInfo.environment
        let directory = environment["DT_BIN"] ?? "/usr/dt/bin"
        guard FileManager.default.fileExists(atPath: directory) else { return }
        let path = environment["PATH"].map { $0.isEmpty ? directory : directory + ":" + $0 } ?? directory
        setenv("PATH", path, 1)
    }
}
