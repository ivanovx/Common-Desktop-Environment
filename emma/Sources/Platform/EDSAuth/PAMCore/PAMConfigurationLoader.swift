import CPAM

/// Чете pam.d директории и класически pam.conf файлове.
///
/// За разлика от Linux-PAM, грешен ред проваля цялата услуга (pam_start връща
/// PAM_ABORT, а причината е в системния журнал), вместо само стека си.
public struct PAMConfigurationLoader: Sendable {
    /// Директории с по един файл на услуга, по ред на предимство.
    public var directories: [String]
    /// Файлове във формата `услуга вид контрол модул аргументи`.
    public var files: [String]
    /// Файлът и всички директории над него да са на root и непроменяеми за други.
    public var requireTrustedOwner: Bool

    static let maximumDepth = 16

    public init(directories: [String], files: [String] = [], requireTrustedOwner: Bool = false) {
        self.directories = directories
        self.files = files
        self.requireTrustedOwner = requireTrustedOwner
    }

    /// Системната конфигурация. EDS_PAM_CONFIG (файл или директория) я заменя,
    /// но не и в setuid/setgid програма.
    public static func system() -> PAMConfigurationLoader {
        if !isPrivilegedExecution, let custom = environmentValue("EDS_PAM_CONFIG") {
            return isDirectory(custom) ? PAMConfigurationLoader(directories: [custom])
                : PAMConfigurationLoader(directories: [], files: [custom])
        }
        var directories = ["/etc/pam.d", "/usr/etc/pam.d", "/usr/lib/pam.d"]
        var files = ["/etc/pam.conf"]
        for top in edsInstallationTops {
            directories.append(top + "/etc/pam.d")
            files.append(top + "/lib/security/pam.conf")
        }
        return PAMConfigurationLoader(directories: directories, files: files, requireTrustedOwner: true)
    }

    public func load(service: String) throws -> PAMServiceConfiguration {
        let name = service.lowercased()
        guard Self.isValidName(name) else { throw PAMStatus.systemError }
        let own = try stacks(of: name, depth: 0)
        let other = try stacks(of: "other", depth: 0)
        guard own != nil || other != nil else { throw PAMStatus.abort }
        var result = PAMServiceConfiguration()
        for type in PAMModuleType.allCases {
            if let entries = own?[type], !entries.isEmpty {
                result.stacks[type] = entries
            } else if let entries = other?[type], !entries.isEmpty {
                result.stacks[type] = entries
            }
        }
        return result
    }

    static func isValidName(_ name: String) -> Bool {
        !name.isEmpty && name != "." && name != ".."
            && name.utf8.allSatisfy { $0 > 0x20 && $0 < 0x7F && $0 != UInt8(ascii: "/") }
    }

    private typealias Stacks = [PAMModuleType: [PAMConfigEntry]]

    private func stacks(of name: String, depth: Int) throws -> Stacks? {
        if let path = directories.lazy.map({ $0 + "/" + name }).first(where: fileExists) {
            return try parse(path: path, service: nil, depth: depth)
        }
        for path in files where fileExists(path) {
            let stacks = try parse(path: path, service: name, depth: depth)
            if !stacks.isEmpty { return stacks }
        }
        return nil
    }

    /// `service` е зададено за pam.conf, където първата дума на реда е услугата.
    private func parse(path: String, service: String?, depth: Int) throws -> Stacks {
        if requireTrustedOwner { try requireTrustedPath(path) }
        guard let text = readText(path) else { throw PAMStatus.abort }
        return try parse(text, file: path, service: service, depth: depth)
    }

    func parse(_ text: String, file: String = "pam.d", service: String? = nil,
               depth: Int = 0) throws -> [PAMModuleType: [PAMConfigEntry]] {
        var result: Stacks = [:]

        for (number, line) in Self.logicalLines(text) {
            func fail(_ reason: String) -> PAMConfigurationError {
                PAMConfigurationError(file: file, line: number, reason: reason)
            }
            guard var words = Self.words(line) else { throw fail("missing ']'") }
            guard !words.isEmpty else { continue }

            func nested(_ name: String) throws -> Stacks {
                guard depth < Self.maximumDepth else { throw fail("files include each other") }
                if name.hasPrefix("/") { return try parse(path: name, service: nil, depth: depth + 1) }
                guard Self.isValidName(name), let found = try stacks(of: name, depth: depth + 1) else {
                    throw fail("cannot find '\(name)'")
                }
                return found
            }

            if service == nil, words[0].lowercased() == "@include" {
                guard words.count == 2 else { throw fail("@include needs one file name") }
                for (type, entries) in try nested(words[1]) { result[type, default: []] += entries }
                continue
            }
            if let service {
                guard words.removeFirst().lowercased() == service else { continue }
            }
            guard words.count >= 3 else { throw fail("expected type, control and module") }

            let quiet = words[0].hasPrefix("-")
            guard let type = PAMModuleType(rawValue: String((quiet ? words[0].dropFirst() : words[0][...])).lowercased()) else {
                throw fail("unknown module type '\(words[0])'")
            }
            let control: PAMControl
            switch words[1].lowercased() {
            case "required": control = .required
            case "requisite": control = .requisite
            case "sufficient": control = .sufficient
            case "optional": control = .optional
            case "include":
                result[type, default: []] += try nested(words[2])[type] ?? []
                continue
            case "substack":
                result[type, default: []] += (try nested(words[2])[type] ?? []).map {
                    var entry = $0
                    entry.level += 1
                    return entry
                }
                continue
            default:
                guard words[1].hasPrefix("[") else { throw fail("unknown control '\(words[1])'") }
                do {
                    control = try Self.bracketControl(words[1])
                } catch let reason as BracketError {
                    throw fail(reason.text)
                }
            }
            result[type, default: []].append(PAMConfigEntry(
                type: type, control: control, modulePath: words[2],
                arguments: words.dropFirst(3).map(Self.unbracket), quiet: quiet))
        }
        return result
    }

    // MARK: редове и думи

    /// Редовете без коментари, слепени при '\' в края.
    static func logicalLines(_ text: String) -> [(number: Int, text: String)] {
        var result: [(number: Int, text: String)] = []
        var pending: (number: Int, text: String)?
        for (index, raw) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            var line = String(raw.prefix { $0 != "#" })
            while let last = line.last, last.isWhitespace { line.removeLast() }
            let continues = line.hasSuffix("\\")
            if continues { line.removeLast() }
            let joined = (number: pending?.number ?? index + 1,
                          text: (pending.map { $0.text + " " } ?? "") + line)
            if continues {
                pending = joined
            } else {
                result.append(joined)
                pending = nil
            }
        }
        if let pending { result.append(pending) }
        return result
    }

    /// Думите на реда; "[...]" е една дума, "\]" вътре е знакът ']'. nil без ']'.
    static func words(_ line: String) -> [String]? {
        var words: [String] = []
        var current = ""
        var inBracket = false, escaped = false
        for character in line {
            if inBracket {
                if escaped {
                    current += character == "]" ? "]" : "\\\(character)"
                    escaped = false
                } else if character == "\\" {
                    escaped = true
                } else {
                    current.append(character)
                    if character == "]" { inBracket = false; words.append(current); current = "" }
                }
            } else if character.isWhitespace {
                if !current.isEmpty { words.append(current); current = "" }
            } else {
                if character == "[" && current.isEmpty { inBracket = true }
                current.append(character)
            }
        }
        if inBracket { return nil }
        if !current.isEmpty { words.append(current) }
        return words
    }

    private static func unbracket(_ word: String) -> String {
        word.hasPrefix("[") && word.hasSuffix("]") ? String(word.dropFirst().dropLast()) : word
    }

    private struct BracketError: Error { let text: String }

    private static func bracketControl(_ token: String) throws -> PAMControl {
        var control = PAMControl([:], default: .bad)
        let fields = unbracket(token).split(whereSeparator: \.isWhitespace)
        guard !fields.isEmpty else { throw BracketError(text: "empty control") }
        for field in fields {
            let pair = field.split(separator: "=", maxSplits: 1).map(String.init)
            guard pair.count == 2, let action = action(pair[1]) else {
                throw BracketError(text: "invalid control '\(field)'")
            }
            if pair[0] == "default" { control.fallback = action; continue }
            guard let status = PAMStatus.configurationNames[pair[0]] else {
                throw BracketError(text: "unknown status '\(pair[0])'")
            }
            control.actions[status] = action
        }
        return control
    }

    private static func action(_ value: String) -> PAMControlAction? {
        switch value {
        case "ok": return .ok
        case "done": return .done
        case "bad": return .bad
        case "die": return .die
        case "ignore": return .ignore
        case "reset": return .reset
        default: return Int(value).flatMap { $0 > 0 ? .jump($0) : nil }
        }
    }
}
