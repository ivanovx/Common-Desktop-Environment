import DtPanelCore
import Foundation
import MotifControls

/// The desktop's Launch menu: favourites, Applications by category, the
/// owner's own entries (window-manager menu, session commands, ...).
///
/// Entries carry a tag into `actions`; the owner performs `.custom` tags
/// itself, applications and commands are started by `DesktopLauncher`.
public final class LaunchMenuModel {
    public enum Action {
        case application(DesktopApplication)
        case command([String])
        case custom(Int)
    }

    public private(set) var actions: [Action] = []

    public init() {}

    public func register(_ action: Action) -> Int {
        actions.append(action)
        return actions.count - 1
    }

    public func action(for entry: CascadeMenuEntry) -> Action? {
        actions.indices.contains(entry.tag) ? actions[entry.tag] : nil
    }

    public func item(_ label: String, icon: String?, _ action: Action) -> CascadeMenuEntry {
        CascadeMenuEntry(label: label, iconKey: icon, tag: register(action))
    }

    /// Banner text along the left edge of the first level.
    public static let bannerTitle = "Common Desktop Environment"

    /// The Launch menu shared by dtwm's front panel and dtpanel:
    /// favourites, Applications, the owner's Workspace cascade, desktop
    /// tools, help, and the session commands the owner implements.
    public func standardEntries(applications: [DesktopApplicationGroup], workspace: CascadeMenuEntry?,
                                about: Action?, lockScreen: Action, logOut: Action) -> [CascadeMenuEntry] {
        let bin = Self.desktopBinary
        let home = ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory()
        var entries: [CascadeMenuEntry] = [
            item("Mail", icon: "Dtmail|DtMail|mail-send-receive", .command([bin("dtmail")])),
            item("Terminal", icon: "Dtterm|Fpterm|utilities-terminal", .command([bin("dtterm")])),
            item("File Manager", icon: "Fphome|Dthome|system-file-manager|user-home",
                 .command([bin("dtfile"), "-dir", home])),
            item("Text Editor", icon: "Dtpenpd|Fppenpd|accessories-text-editor", .command([bin("dtpad")])),
            .separator(),
            applicationsMenu(applications),
        ]
        if let workspace { entries.append(workspace) }
        entries += [
            item("Application Manager", icon: "Fpapps|Dtapps|applications-other",
                 .command([bin("dtaction"), "Dtappmgr"])),
            .separator(),
            item("Control Panel", icon: "preferences-system|Fpstyle", .command([bin("dtcontrol")])),
            item("Style Manager", icon: "Fpstyle|Dtstyle|preferences-desktop", .command([bin("dtstyle")])),
            item("Help", icon: "Fphelp|Dthelp|help-browser",
                 .command([bin("dthelpview"), "-helpVolume", "Intromgr"])),
        ]
        if let about { entries.append(item("About Desktop", icon: "Dtinfo|help-about", about)) }
        entries += [
            .separator(),
            item("Lock Screen", icon: "Dtkey|system-lock-screen", lockScreen),
            item("Log Out", icon: "application-exit|system-log-out|Dtexec", logOut),
        ]
        return entries
    }

    /// CDE clients live in /usr/dt/bin, which is not always on PATH.
    public static func desktopBinary(_ name: String) -> String {
        let environment = ProcessInfo.processInfo.environment
        var directories: [String] = []
        if let top = environment["CDE_INSTALLATION_TOP"], !top.isEmpty { directories.append("\(top)/bin") }
        directories.append("/usr/dt/bin")
        for directory in directories where FileManager.default.isExecutableFile(atPath: "\(directory)/\(name)") {
            return "\(directory)/\(name)"
        }
        return name
    }

    /// "Applications" with one cascade per freedesktop category.
    public func applicationsMenu(_ groups: [DesktopApplicationGroup],
                                 label: String = "Applications") -> CascadeMenuEntry {
        let categories = groups.map { group in
            CascadeMenuEntry(
                label: group.category.rawValue,
                iconKey: Self.categoryIcon(group.category),
                kind: .submenu(group.applications.map { application in
                    item(application.name, icon: Self.applicationIcon(application), .application(application))
                })
            )
        }
        return CascadeMenuEntry(label: label, iconKey: "Dtapps|applications-other|applications-utilities",
                                kind: .submenu(categories))
    }

    /// Every icon key in `entries`, for DesktopIconCache.preload.
    public static func iconKeys(_ entries: [CascadeMenuEntry]) -> [String] {
        entries.flatMap { entry -> [String] in
            var keys = entry.iconKey.map { [$0] } ?? []
            if case .submenu(let children) = entry.kind { keys += iconKeys(children) }
            return keys
        }
    }

    public static func applicationIcon(_ application: DesktopApplication) -> String {
        [application.icon, "application-x-executable", "Dtexec"].compactMap { $0 }.joined(separator: "|")
    }

    public static func categoryIcon(_ category: DesktopApplicationCategory) -> String {
        switch category {
        case .accessories: return "Dtautil|applications-accessories|applications-utilities"
        case .games: return "DtGamesCards|applications-games"
        case .graphics: return "DtGraphics|applications-graphics"
        case .internet: return "applications-internet|Dtmail"
        case .multimedia: return "Dtapplications-multimedia|applications-multimedia"
        case .office: return "DtOffice|applications-office|x-office-document"
        case .programming: return "DtBldr|applications-development|applications-engineering"
        case .systemTools: return "DtSystem|applications-system"
        case .education: return "DtEducation|applications-education"
        case .science: return "applications-science|DtEducation"
        case .settings: return "Dtstyle|preferences-system"
        case .other: return "Dtapps|applications-other"
        }
    }
}

/// Starts applications detached from the caller's event loop.
public enum DesktopLauncher {
    public static func launch(_ application: DesktopApplication, terminal: [String] = ["dtterm", "-e"]) -> Error? {
        guard !application.command.isEmpty else { return nil }
        let command = application.runsInTerminal ? terminal + application.command : application.command
        return run(command, directory: application.workingDirectory)
    }

    public static func run(_ command: [String], directory: String? = nil) -> Error? {
        guard let first = command.first else { return nil }
        let process = Process()
        if first.contains("/") {
            process.executableURL = URL(fileURLWithPath: first)
            process.arguments = Array(command.dropFirst())
        } else {
            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            process.arguments = command
        }
        // A stale Path= in a .desktop file must not stop the program.
        var isDirectory: ObjCBool = false
        if let directory, FileManager.default.fileExists(atPath: directory, isDirectory: &isDirectory),
           isDirectory.boolValue {
            process.currentDirectoryURL = URL(fileURLWithPath: directory, isDirectory: true)
        }
        process.standardInput = FileHandle.nullDevice
        do {
            try process.run()
            return nil
        } catch {
            return error
        }
    }
}
