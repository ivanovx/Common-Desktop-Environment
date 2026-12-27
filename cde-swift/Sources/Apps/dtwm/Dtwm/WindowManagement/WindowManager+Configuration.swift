import CDEBus
import CX11
import DtPanelCore
import MotifControls
import MotifGraphics
import MotifX11
import DtwmCore
import Foundation
#if canImport(Glibc)
import Glibc
#endif

extension WindowManager {
    static func systemConfigurationFiles(
        environment: [String: String], applicationIdentity: String
    ) -> [URL] {
        let prefix = environment["CDE_INSTALLATION_TOP"] ?? "/usr/dt"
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

    static func openedResourceDatabase(
        displayName: String?,
        applicationIdentity: String,
        applicationName: String?,
        screenNumber: Int32?,
        language: String? = nil
    ) -> String {
        let display: OpaquePointer?
        if let displayName {
            display = displayName.withCString { XOpenDisplay($0) }
        } else {
            display = XOpenDisplay(nil)
        }
        guard let display else { return "" }
        defer { XCloseDisplay(display) }
        let serverDatabase = XResourceManagerString(display).map { String(cString: $0) } ?? ""
        let screenIndex = screenNumber ?? XDefaultScreen(display)
        let screenDatabase = XScreenResourceString(XScreenOfDisplay(display, screenIndex))
            .map { String(cString: $0) } ?? ""
        var environment = ProcessInfo.processInfo.environment
        if let language { environment["LC_ALL"] = language }
        return MwmResourceSourceLoader.load(
            applicationIdentity: applicationIdentity,
            applicationName: applicationName,
            serverDatabase: serverDatabase,
            screenDatabase: screenDatabase,
            environment: environment,
            hostName: displayName.flatMap { name in
                let host = name.split(separator: ":", maxSplits: 1).first.map(String.init) ?? ""
                return host.isEmpty || host == "unix" ? nil : host
            } ?? ProcessInfo.processInfo.hostName
        )
    }
}
