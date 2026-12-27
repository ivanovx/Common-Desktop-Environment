import CDEFreedesktop
import CDEText
import CDEWork
import Foundation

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
        var files: [(id: String, path: String)] = []
        for dataDirectory in dataDirectories {
            let appDirectory = dataDirectory.appendingPathComponent("applications", isDirectory: true)
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: appDirectory.path, isDirectory: &isDirectory),
                  isDirectory.boolValue else { continue }
            for file in desktopFiles(in: appDirectory, diagnostics: &diagnostics) {
                let relativePath = String(file.path.dropFirst(appDirectory.path.count + 1))
                let id = relativePath.replacingOccurrences(of: "/", with: "-")
                if seenIDs.insert(id).inserted { files.append((id, file.path)) }
            }
        }

        var applications: [DesktopApplication] = []
        for result in read(files) {
            switch result {
            case .success(let application): if let application { applications.append(application) }
            case .failure(let failure): diagnostics.append(failure.description)
            }
        }

        var grouped: [DesktopApplicationCategory: [DesktopApplication]] = [:]
        for application in applications {
            let category = DesktopApplicationCategory.category(for: application.categories)
            grouped[category, default: []].append(application)
        }

        return DesktopApplicationCategory.allCases.compactMap { category in
            guard var entries = grouped[category], !entries.isEmpty else { return nil }
            entries.sort { NameOrder.precedes($0.name, $1.name) }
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

    private struct ReadFailure: Error { let description: String }

    /// Reads and parses the files on several cores; the order stays.
    private func read(_ files: [(id: String, path: String)]) -> [Result<DesktopApplication?, ReadFailure>] {
        var results = [Result<DesktopApplication?, ReadFailure>](repeating: .success(nil), count: files.count)
        results.withUnsafeMutableBufferPointer { results in
            // Each call writes its own element.
            nonisolated(unsafe) let results = results
            BackgroundWork.parallel(files.count) { index in
                let (id, path) = files[index]
                do {
                    let text = try String(contentsOf: URL(fileURLWithPath: path), encoding: .utf8)
                    guard let entry = DesktopEntry(text, id: id, path: path),
                          let application = DesktopApplicationParser.parse(entry), isAvailable(entry) else { return }
                    results[index] = .success(application)
                } catch {
                    results[index] = .failure(ReadFailure(description: "не мога да прочета \(path): \(error)"))
                }
            }
        }
        return results
    }

    private func isAvailable(_ entry: DesktopEntry) -> Bool {
        guard let program = entry.value("TryExec") else { return true }
        return BaseDirectories.program(program, path: ProcessInfo.processInfo.environment["PATH"]) != nil
    }
}
