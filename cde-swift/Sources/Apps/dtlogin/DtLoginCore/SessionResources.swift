// Порт на LoadXloginResources и LoadAltDtsResources от dtlogin/session.c:
// ресурсите на екрана за вход и списъкът с другите работни среди от Xresources.d.
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).
//
// В C xrdb ги качваше на сървъра, за да ги прочете dtgreet, и после ги четеше
// обратно. Сега екранът получава каквото му трябва през средата, затова файловете
// се четат направо, без xrdb и без cpp: условията (#if WIDTH...) не се смятат.

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// Избор в списъка "Session Type". `code` е изходният код на екрана (Notify).
public struct SessionChoice: Equatable {
    public var code: Int
    public var name: String
    public init(code: Int, name: String) { self.code = code; self.name = name }

    /// Форматът на GreeterVariable.sessions: ред "код=име" за всеки избор.
    public static func encode(_ list: [SessionChoice]) -> String {
        list.map { "\($0.code)=" + String($0.name.map { $0 == "\n" ? " " : $0 }) }.joined(separator: "\n")
    }

    public static func decode(_ text: String) -> [SessionChoice] {
        text.split(separator: "\n").compactMap { line in
            guard let eq = line.firstIndex(of: "="), let code = Int(line[..<eq]) else { return nil }
            return SessionChoice(code: code, name: String(line[line.index(after: eq)...]))
        }
    }
}

public struct SessionResources {
    public private(set) var database = ResourceDatabase()
    public private(set) var alternatives: [SessionChoice] = []
    private var count = 0

    public static func load(display d: ManagedDisplay, paths: BuildPaths, logger: Logger = .shared) -> SessionResources {
        var result = SessionResources()
        let languages = d.language.isEmpty || d.language == "C" ? ["C"] : [d.language, "C"]

        if let template = d.resources.resources {
            let candidates = languages.map { ResourceLoader.expandLang(template, $0) }
            if let loaded = candidates.lazy.compactMap(ResourceDatabase.load(path:)).first {
                result.database = loaded
            } else {
                logger.debug("No login screen resources in \(candidates.joined(separator: ", "))\n")
            }
        }

        // Xresources.d: всяка среда е отделен файл с altDtName, altDtKey и altDtStart.
        for language in languages {
            let files = alternativeFiles(directories: [paths.installationTop, paths.configurationTop]
                .map { "\($0)/config/\(language)/Xresources.d" })
            guard !files.isEmpty else { continue }
            for file in files { result.addAlternative(file, displayName: d.name, logger: logger) }
            break
        }
        result.database.put(specifier: "Dtlogin*altDts", value: String(result.count))
        return result
    }

    /// Файловете, подредени по име. При еднакви имена печели по-късната директория.
    static func alternativeFiles(directories: [String]) -> [String] {
        var found: [String: String] = [:]
        for directory in directories {
            guard let dir = opendir(directory) else { continue }
            defer { closedir(dir) }
            while let entry = readdir(dir) {
                let name = withUnsafePointer(to: &entry.pointee.d_name) {
                    $0.withMemoryRebound(to: CChar.self, capacity: 256) { String(cString: $0) }
                }
                if !name.hasPrefix("."), !name.hasSuffix("~") { found[name] = directory + "/" + name }
            }
        }
        return found.sorted { $0.key.utf8.lexicographicallyPrecedes($1.key.utf8) }.map(\.value)
    }

    private mutating func addAlternative(_ file: String, displayName: String, logger: Logger) {
        guard let db = ResourceDatabase.load(path: file) else { return }
        func get(_ name: String) -> String? {
            db.get(name: "Dtlogin.altDt" + name, class: "Dtlogin.AltDt" + name)
        }
        guard let start = get("Start") else {
            logger.debug("\(file) has no altDtStart\n")
            return
        }
        count += 1
        database.put(specifier: "Dtlogin*altDtStart\(count)", value: start)
        // Средата се предлага само ако програмата ѝ (altDtKey) е инсталирана.
        guard get("Key").map({ access($0, X_OK) == 0 }) ?? true else { return }
        let name = Self.expand(get("Name") ?? "Alternate Desktop \(count)", displayName: displayName)
        alternatives.append(SessionChoice(code: Notify.altDts + count, name: name))
    }

    static func expand(_ text: String, displayName: String) -> String {
        var out = ""
        var rest = Substring(text)
        while !rest.isEmpty {
            if rest.hasPrefix("%DisplayName%") {
                out += displayName
                rest = rest.dropFirst(13)
            } else if rest.hasPrefix("%LocalHost%") {
                out += LocalHost.name
                rest = rest.dropFirst(11)
            } else {
                out.append(rest.removeFirst())
            }
        }
        return out
    }

    /// Заглавието на екрана; nil = по подразбиране.
    public func greeting(displayName: String) -> String? {
        database.get(name: "Dtlogin.login.greeting.labelString", class: "Dtlogin.Login.Greeting.LabelString")
            .flatMap { $0.isEmpty ? nil : Self.expand($0, displayName: displayName) }
    }

    /// Всичко, което потребителят може да избере.
    public var choices: [SessionChoice] {
        [SessionChoice(code: Notify.dt, name: "CDE Desktop"),
         SessionChoice(code: Notify.lastDt, name: "Last Session")] + alternatives
            + [SessionChoice(code: Notify.failsafe, name: "Failsafe Session")]
    }
}
