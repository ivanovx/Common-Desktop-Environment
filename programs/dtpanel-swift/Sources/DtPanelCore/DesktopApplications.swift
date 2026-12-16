import Foundation

public struct DesktopApplication: Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var command: [String]
    public var icon: String?
    public var categories: [String]
    public var workingDirectory: String?
    public var runsInTerminal: Bool
}

public enum DesktopApplicationCategory: String, CaseIterable, Sendable {
    case accessories = "Accessories"
    case games = "Games"
    case graphics = "Graphics"
    case internet = "Internet"
    case multimedia = "Multimedia"
    case office = "Office"
    case programming = "Programming"
    case systemTools = "System Tools"
    case education = "Education"
    case science = "Science"
    case settings = "Settings"
    case other = "Other"

    static func category(for values: [String]) -> DesktopApplicationCategory {
        let values = Set(values)
        if values.contains("Utility") { return .accessories }
        if values.contains("Game") { return .games }
        if values.contains("Graphics") { return .graphics }
        if values.contains("Network") { return .internet }
        if ["AudioVideo", "Audio", "Video"].contains(where: values.contains) { return .multimedia }
        if values.contains("Office") { return .office }
        if values.contains("Development") { return .programming }
        if values.contains("System") { return .systemTools }
        if values.contains("Education") { return .education }
        if values.contains("Science") { return .science }
        if values.contains("Settings") { return .settings }
        return .other
    }
}

public struct DesktopApplicationGroup: Equatable, Sendable {
    public var category: DesktopApplicationCategory
    public var applications: [DesktopApplication]
}

public struct DesktopApplicationCatalog {
    private let dataDirectories: [URL]

    public init(environment: [String: String] = ProcessInfo.processInfo.environment) {
        let home = environment["HOME"] ?? NSHomeDirectory()
        let userData = environment["XDG_DATA_HOME"].flatMap { $0.isEmpty ? nil : $0 }
            .map { URL(fileURLWithPath: $0, isDirectory: true) }
            ?? URL(fileURLWithPath: home, isDirectory: true).appendingPathComponent(".local/share")
        var cdeDataPaths: [String] = []
        if let installTop = environment["CDE_INSTALLATION_TOP"], !installTop.isEmpty {
            cdeDataPaths.append(URL(fileURLWithPath: installTop, isDirectory: true)
                .appendingPathComponent("share", isDirectory: true).path)
        }
        if let dataTop = environment["CDE_DATA_TOP"], !dataTop.isEmpty {
            cdeDataPaths.append(dataTop)
            cdeDataPaths.append(URL(fileURLWithPath: dataTop, isDirectory: true)
                .appendingPathComponent("share", isDirectory: true).path)
        }
        if let argument = CommandLine.arguments.first, argument.contains("/") {
            let executable = URL(fileURLWithPath: argument).resolvingSymlinksInPath()
            let prefix = executable.deletingLastPathComponent().deletingLastPathComponent()
            cdeDataPaths.append(prefix.appendingPathComponent("share", isDirectory: true).path)
        }
        let systemPaths = (environment["XDG_DATA_DIRS"] ?? "")
            .split(separator: ":")
        let systemData = (systemPaths.isEmpty ? ["/usr/local/share", "/usr/share"] : systemPaths.map(String.init))
            .map { URL(fileURLWithPath: $0, isDirectory: true) }
        var seenPaths = Set<String>()
        dataDirectories = ([userData] + cdeDataPaths.map { URL(fileURLWithPath: $0, isDirectory: true) } + systemData)
            .filter { seenPaths.insert($0.standardizedFileURL.path).inserted }
    }

    public init(dataDirectories: [URL]) {
        self.dataDirectories = dataDirectories
    }

    public func load(diagnostics: inout [String]) -> [DesktopApplicationGroup] {
        var seenIDs = Set<String>()
        var applications: [DesktopApplication] = []
        let fileManager = FileManager.default

        for dataDirectory in dataDirectories {
            let appDirectory = dataDirectory.appendingPathComponent("applications", isDirectory: true)
            var isDirectory: ObjCBool = false
            guard fileManager.fileExists(atPath: appDirectory.path, isDirectory: &isDirectory),
                  isDirectory.boolValue else { continue }

            for file in desktopFiles(in: appDirectory, diagnostics: &diagnostics) {
                let relativePath = String(file.path.dropFirst(appDirectory.path.count + 1))
                let id = relativePath.replacingOccurrences(of: "/", with: "-")
                guard seenIDs.insert(id).inserted else { continue }

                do {
                    let text = try String(contentsOf: file, encoding: .utf8)
                    if let application = DesktopApplicationParser.parse(text, id: id, filePath: file.path),
                       applicationIsAvailable(text: text) {
                        applications.append(application)
                    }
                } catch {
                    diagnostics.append("не мога да прочета \(file.path): \(error)")
                }
            }
        }

        var grouped: [DesktopApplicationCategory: [DesktopApplication]] = [:]
        for application in applications {
            let category = DesktopApplicationCategory.category(for: application.categories)
            grouped[category, default: []].append(application)
        }

        return DesktopApplicationCategory.allCases.compactMap { category in
            guard var entries = grouped[category], !entries.isEmpty else { return nil }
            entries.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            return DesktopApplicationGroup(category: category, applications: entries)
        }
    }

    private func desktopFiles(in directory: URL, diagnostics: inout [String]) -> [URL] {
        let fileManager = FileManager.default
        var files: [URL] = []
        var visited = Set<String>()

        func visit(_ current: URL) {
            let path = current.resolvingSymlinksInPath().standardizedFileURL.path
            guard visited.insert(path).inserted else { return }

            let children: [URL]
            do {
                children = try fileManager.contentsOfDirectory(
                    at: current, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]
                )
            } catch {
                diagnostics.append("не мога да прочета директория \(current.path): \(error)")
                return
            }

            for child in children.sorted(by: { $0.path < $1.path }) {
                do {
                    if try child.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true {
                        visit(child)
                    } else if child.pathExtension.lowercased() == "desktop" {
                        files.append(child)
                    }
                } catch {
                    diagnostics.append("не мога да проверя \(child.path): \(error)")
                }
            }
        }

        visit(directory)
        return files
    }

    private func applicationIsAvailable(text: String) -> Bool {
        guard let tryExec = DesktopApplicationParser.value("TryExec", in: text) else { return true }
        if tryExec.contains("/") { return FileManager.default.isExecutableFile(atPath: tryExec) }
        let paths = (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":")
        return paths.contains {
            FileManager.default.isExecutableFile(
                atPath: URL(fileURLWithPath: String($0), isDirectory: true)
                    .appendingPathComponent(tryExec).path
            )
        }
    }
}

public enum DesktopApplicationParser {
    public static func parse(_ text: String, id: String, filePath: String) -> DesktopApplication? {
        var section = ""
        var fields: [String: String] = [:]
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            if line.hasPrefix("[") && line.hasSuffix("]") {
                section = String(line.dropFirst().dropLast())
                continue
            }
            guard section == "Desktop Entry",
                  let separator = line.firstIndex(of: "=") else { continue }
            let key = String(line[..<separator])
            fields[key] = String(line[line.index(after: separator)...])
        }

        guard fields["Type"] == "Application",
              fields["Hidden"]?.lowercased() != "true",
              fields["NoDisplay"]?.lowercased() != "true",
              let rawName = fields["Name"],
              let name = unescape(rawName), !name.isEmpty else { return nil }

        let icon = fields["Icon"].flatMap(unescape)
        let command: [String]
        if let rawExec = fields["Exec"] {
            command = commandArguments(rawExec, name: name, icon: icon, filePath: filePath)
        } else if fields["DBusActivatable"]?.lowercased() == "true" {
            let desktopID = id.hasSuffix(".desktop") ? String(id.dropLast(".desktop".count)) : id
            command = ["gtk-launch", desktopID]
        } else {
            return nil
        }
        guard !command.isEmpty else { return nil }
        let categories = fields["Categories"].flatMap(unescape)?
            .split(separator: ";").map(String.init) ?? []

        return DesktopApplication(
            id: id,
            name: name,
            command: command,
            icon: icon,
            categories: categories,
            workingDirectory: fields["Path"].flatMap(unescape),
            runsInTerminal: fields["Terminal"]?.lowercased() == "true"
        )
    }

    static func value(_ key: String, in text: String) -> String? {
        var section = ""
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("[") && line.hasSuffix("]") {
                section = String(line.dropFirst().dropLast())
            } else if section == "Desktop Entry", line.hasPrefix("\(key)=") {
                return unescape(String(line.dropFirst(key.count + 1)))
            }
        }
        return nil
    }

    private static func commandArguments(_ exec: String, name: String, icon: String?,
                                         filePath: String) -> [String] {
        var tokens: [String] = []
        var token = ""
        var inQuotes = false
        var escaped = false
        var started = false

        for character in exec {
            if escaped {
                token.append(character)
                escaped = false
                started = true
            } else if character == "\\" {
                escaped = true
                started = true
            } else if character == "\"" {
                inQuotes.toggle()
                started = true
            } else if character.isWhitespace && !inQuotes {
                if started {
                    tokens.append(token)
                    token = ""
                    started = false
                }
            } else {
                token.append(character)
                started = true
            }
        }
        if escaped { token.append("\\") }
        if started { tokens.append(token) }
        guard !inQuotes else { return [] }

        var result: [String] = []
        for value in tokens {
            if value == "%i" {
                if let icon = icon, !icon.isEmpty { result += ["--icon", icon] }
                continue
            }
            let characters = Array(value)
            var expanded = ""
            var index = 0
            while index < characters.count {
                guard characters[index] == "%" else {
                    expanded.append(characters[index])
                    index += 1
                    continue
                }
                index += 1
                guard index < characters.count else { continue }
                switch characters[index] {
                case "%": expanded.append("%")
                case "c": expanded += name
                case "k": expanded += filePath
                default: break
                }
                index += 1
            }
            if !expanded.isEmpty { result.append(expanded) }
        }
        return result
    }

    private static func unescape(_ value: String) -> String? {
        var output = ""
        var escaped = false
        for character in value {
            if escaped {
                switch character {
                case "s": output.append(" ")
                case "n": output.append("\n")
                case "t": output.append("\t")
                case "r": output.append("\r")
                case "\\": output.append("\\")
                default: return nil
                }
                escaped = false
            } else if character == "\\" {
                escaped = true
            } else {
                output.append(character)
            }
        }
        return escaped ? nil : output
    }
}
