import Foundation

/// What the session starts: the command line first, then the resources,
/// then the defaults.
struct StartupPlan: CustomStringConvertible {
    let windowManager: [String]
    let panel: [String]?
    let desktop: [String]?
    let windowManagerTimeout: Int
    private let resourceFiles: [URL]
    private let resourceDatabase: String?

    init(_ options: SessionOptions) throws {
        let files = configFiles()
        let database = currentXResourceDatabase()
        resourceFiles = files
        resourceDatabase = database
        /// `Dtsession*name`, then `Dtsession.name`.
        func resource(_ name: String) -> String? {
            resourceValue("Dtsession*\(name)", in: files, resourceDatabase: database)
                ?? resourceValue("Dtsession.\(name)", in: files, resourceDatabase: database)
        }

        windowManagerTimeout = Self.timeout(options, resource: resourceValue(
            "Dtsession*waitWmTimeout", in: files, resourceDatabase: database))
        let wm = splitCommand(options.windowManager ?? resource("wmStartupCommand") ?? defaultWindowManager())
        let panel = (options.panel ?? resource("panelStartupCommand") ?? Self.defaultPanel(besides: wm.first ?? ""))
            .map(splitCommand).flatMap { $0 == ["none"] ? nil : $0 }
        guard !wm.isEmpty, panel?.isEmpty != true else { throw SessionError.usage("empty startup command") }
        windowManager = try Self.runnable(wm)
        self.panel = panel
        desktop = (options.desktop ?? resource("desktopStartupCommand"))
            .map(splitCommand).flatMap { $0.isEmpty || $0 == ["none"] ? nil : $0 }
    }

    /// For `--dry-run`.
    var description: String {
        let builtIn = hasBuiltInPanel(windowManager[0]) ? "built into the window manager" : "not configured"
        return """
        window manager: \(windowManager.joined(separator: " "))
        panel: \(panel?.joined(separator: " ") ?? builtIn)
        desktop: \(desktop?.joined(separator: " ") ?? "not configured")
        resources: \(resourceFiles.map(\.path).joined(separator: ", "))
        X resource database: \(resourceDatabase == nil ? "unavailable" : "loaded")
        window manager ready timeout: \(windowManagerTimeout)s
        """
    }

    private static func timeout(_ options: SessionOptions, resource: String?) -> Int {
        guard !options.windowManagerTimeoutExplicit, let seconds = resource.flatMap({ Int($0) }),
              (1...300).contains(seconds) else { return options.windowManagerTimeout }
        return seconds
    }

    /// dtpanel, for a window manager that has no panel of its own.
    private static func defaultPanel(besides windowManager: String) -> String? {
        guard !hasBuiltInPanel(windowManager) else { return nil }
        var candidates: [String] = []
        if let ownPath = executablePath(CommandLine.arguments[0]) {
            candidates.append(URL(fileURLWithPath: ownPath).deletingLastPathComponent()
                .appendingPathComponent("dtpanel").path)
        }
        if let prefix = ProcessInfo.processInfo.environment["CDE_INSTALLATION_TOP"] {
            candidates.append(URL(fileURLWithPath: prefix).appendingPathComponent("bin/dtpanel").path)
        }
        candidates += ["/usr/dt/bin/dtpanel", "dtpanel"]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// `command`, or the default window manager when it cannot be started.
    private static func runnable(_ command: [String]) throws -> [String] {
        guard executablePath(command[0]) == nil else { return command }
        let fallback = defaultWindowManager()
        guard executablePath(fallback) != nil else { throw SessionError.missingExecutable(command[0]) }
        fputs("dtsession-swift: cannot start '\(command[0])'; falling back to '\(fallback)'\n", stderr)
        return [fallback]
    }
}
