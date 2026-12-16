import Foundation

/// Намира и чете `.fp` / `.dt` файловете (еквивалент на `_DtDbRead` + `DTDATABASESEARCHPATH`).
public struct FpLoader: Sendable {
    /// Директории по приоритет: първата е с НАЙ-висок приоритет (потребителската).
    public var searchDirectories: [String]
    public var environment: [String: String]

    public init(searchDirectories: [String]? = nil,
                environment: [String: String] = ProcessInfo.processInfo.environment) {
        self.environment = environment
        self.searchDirectories = searchDirectories ?? Self.defaultSearchDirectories(environment: environment)
    }

    public static func defaultSearchDirectories(environment: [String: String]) -> [String] {
        let home = environment["HOME"] ?? NSHomeDirectory()
        var dirs: [String]
        if let custom = environment["DTDATABASESEARCHPATH"], !custom.isEmpty {
            dirs = custom.split(separator: ",").map {
                String($0).trimmingCharacters(in: .whitespaces)
                    .replacingOccurrences(of: "%L", with: "C")
                    .replacingOccurrences(of: "%l", with: "C")
            }
        } else {
            dirs = ["\(home)/.dt/types",
                    "/etc/dt/appconfig/types/C",
                    "/usr/local/dt/appconfig/types/C",
                    "/usr/dt/appconfig/types/C"]
        }
        // Като в C кода: динамичната директория на панела е винаги с най-висок приоритет.
        dirs.insert("\(home)/.dt/types/fp_dynamic", at: 0)
        return dirs.map { $0.hasPrefix("~/") ? home + $0.dropFirst(1) : $0 }
    }

    /// Чете всички файлове с дадено разширение. Редът е „най-нисък приоритет първо“,
    /// така че потребителските записи се четат последни и имат предимство при дубликати.
    public func loadRecords(fileExtension ext: String,
                            diagnostics: inout [FpDiagnostic]) -> [FpRecord] {
        let reader = FpReader(environment: environment)
        var all: [FpRecord] = []
        let fm = FileManager.default
        var seen = Set<String>()
        for dir in searchDirectories.reversed() {
            guard let names = try? fm.contentsOfDirectory(atPath: dir) else { continue }
            for name in names.sorted() where name.hasSuffix("." + ext) {
                let path = (dir as NSString).appendingPathComponent(name)
                guard seen.insert(path).inserted else { continue }
                all += readFile(path, reader: reader, diagnostics: &diagnostics)
            }
        }
        return all
    }

    public func readFile(_ path: String, reader: FpReader? = nil,
                         diagnostics: inout [FpDiagnostic]) -> [FpRecord] {
        let r = reader ?? FpReader(environment: environment)
        guard let data = FileManager.default.contents(atPath: path) else {
            diagnostics.append(.init(.error, "Файлът не може да бъде прочетен", source: path))
            return []
        }
        let text = String(decoding: data, as: UTF8.self)
        return r.parse(text, source: path, diagnostics: &diagnostics)
    }

    /// Зарежда и обработва цялата конфигурация на панела.
    /// Ако са зададени `explicitFiles`, се четат само те (вместо търсене в директориите).
    public func loadConfiguration(explicitFiles: [String] = []) throws -> FpConfiguration {
        var diag: [FpDiagnostic] = []
        var records: [FpRecord] = []
        if explicitFiles.isEmpty {
            records = loadRecords(fileExtension: "fp", diagnostics: &diag)
        } else {
            for f in explicitFiles { records += readFile(f, diagnostics: &diag) }
        }
        return try FpResolver().resolve(records: records, diagnostics: diag)
    }

    /// Директории с икони (най-висок приоритет първо), отговарят на `types` пътищата.
    public func iconDirectories() -> [String] {
        let home = environment["HOME"] ?? NSHomeDirectory()
        var dirs = ["\(home)/.dt/icons"]
        if let configured = environment["CDE_CONFIGURATION_TOP"], !configured.isEmpty {
            dirs.append("\(configured)/appconfig/icons/C")
        }
        if let data = environment["CDE_DATA_TOP"], !data.isEmpty {
            dirs.append("\(data)/appconfig/icons/C")
        }
        if let install = environment["CDE_INSTALLATION_TOP"], !install.isEmpty {
            dirs.append("\(install)/appconfig/icons/C")
        }
        dirs += ["/etc/dt/appconfig/icons/C", "/usr/local/dt/appconfig/icons/C", "/usr/dt/appconfig/icons/C"]
        return dirs
    }
}
