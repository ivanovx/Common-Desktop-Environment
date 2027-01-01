// DATA_CRITERIA and DATA_ATTRIBUTES: what kind of thing a file or a buffer
// is, and what can be done with it (DtSvc Dts.c, DtsMM.c, DtsDb.c).

import Foundation

/// The data types of the database.
public struct DataTypes: Sendable {
    public static let unknown = "UNKNOWN"
    public static let brokenLink = "BROKEN_LINK"
    public static let recursiveLink = "RECURSIVE_LINK"
    static let directoryTypeFile = ".DtDirDataType"

    private struct Attributes: Sendable { var fields: [DatabaseField]; var isSynthetic = false }

    private var attributes: [String: Attributes] = [:]
    /// Criteria that only one name, or only names with one suffix, can meet.
    private var byName: [String: [DataCriteria]] = [:]
    private var bySuffix: [String: [DataCriteria]] = [:]
    private var others: [DataCriteria] = []

    init(criteria: [DatabaseRecord], attributes records: [DatabaseRecord], actions: [Action]) {
        for record in records where attributes[record.name] == nil {
            attributes[record.name] = Attributes(fields: record.fields.filter { !$0.value.isEmpty })
        }
        var known = Set<String>(), all: [DataCriteria] = []
        for record in criteria where known.insert(record.name).inserted { all.append(DataCriteria(record: record)) }
        // An executable file named as an action looks and works like it.
        for action in actions where known.insert(action.name).inserted {
            all.append(DataCriteria(action: action.name))
        }
        for action in actions where attributes[action.name] == nil {
            var fields = [
                DatabaseField(name: "ACTIONS", value: action.name),
                DatabaseField(name: "IS_ACTION", value: "True"), DatabaseField(name: "IS_TEXT", value: "False"),
                DatabaseField(name: "COPY_TO_ACTION", value: action.name),
                DatabaseField(name: "IS_SYNTHETIC", value: "True"),
            ]
            for (name, value) in [("DESCRIPTION", action.summary), ("ICON", action.icon), ("LABEL", action.label)] {
                if let value { fields.append(DatabaseField(name: name, value: value)) }
            }
            attributes[action.name] = Attributes(fields: fields, isSynthetic: true)
        }

        let ordered = all.enumerated().sorted {
            if DataCriteria.precedes($0.element, $1.element) { return true }
            if DataCriteria.precedes($1.element, $0.element) { return false }
            return $0.offset < $1.offset
        }.map(\.element)
        for criteria in ordered {
            if criteria.isSynthetic {
                byName[criteria.name, default: []].append(criteria)
            } else if let pattern = (criteria.namePattern ?? criteria.path)?.single {
                let last = pattern.source.split(separator: "/", omittingEmptySubsequences: false).last ?? ""
                if !last.isEmpty, !Glob.isSpecial(last) {
                    byName[String(last), default: []].append(criteria)
                } else if let dot = last.lastIndex(of: "."), !Glob.isSpecial(last[dot...]) {
                    bySuffix[String(last[dot...]), default: []].append(criteria)
                } else {
                    others.append(criteria)
                }
            } else {
                others.append(criteria)
            }
        }
    }

    // MARK: types

    /// The type of a file, as dtfile shows it. A link has the type of what
    /// it points to, unless a criterion asks about the link itself.
    public func type(ofFile path: String) -> String {
        let subject = Subject(path: path)
        if fileStatus(path) == nil {
            guard errno != ELOOP else { return Self.recursiveLink }
            if subject.link != nil { return Self.brokenLink }
        } else if subject.status?.isDirectory == true, let type = Self.directoryType(path) {
            return type
        }
        return type(of: subject)
    }

    /// The type of data that is not in a file, from its contents and perhaps
    /// a name.
    public func type(ofBuffer bytes: [UInt8], name: String? = nil) -> String {
        type(of: Subject(buffer: bytes, name: name))
    }

    private func type(of subject: Subject) -> String {
        var groups: [[DataCriteria]] = []
        if let name = subject.name {
            groups = [byName[name] ?? []]
            if let dot = name.lastIndex(of: ".") { groups.append(bySuffix[String(name[dot...])] ?? []) }
        }
        groups.append(others)
        for group in groups {
            if let found = group.first(where: subject.satisfies) { return found.typeName }
        }
        return Self.unknown
    }

    /// The type that somebody gave to a directory (`DtDtsSetDataType`).
    static func directoryType(_ path: String) -> String? {
        let file = path + "/" + directoryTypeFile
        guard access(file, R_OK) == 0 else { return nil }
        var reader = DatabaseReader(kinds: ["DIR_INFO"], environment: [:])
        // The record has no name of its own.
        guard let text = try? String(contentsOfFile: file, encoding: .utf8) else { return nil }
        reader.read(text.replacingOccurrences(of: "DIR_INFO", with: "DIR_INFO -"), file: file)
        return reader.records.first?["DATA_ATTRIBUTES_NAME"]
    }

    /// Gives a directory a type; one that has another is only changed with
    /// `override`. The type the directory has afterwards.
    @discardableResult
    public static func setType(_ type: String, ofDirectory path: String, override: Bool = false) throws -> String {
        if !override, let current = directoryType(path) { return current }
        try "DIR_INFO\n{\n\tDATA_ATTRIBUTES_NAME\t\(type)\n}\n"
            .write(toFile: path + "/" + directoryTypeFile, atomically: true, encoding: .utf8)
        return type
    }

    // MARK: attributes

    public var typeNames: [String] { attributes.keys.sorted() }

    public static func isTrue(_ value: String?) -> Bool { ["true", "yes", "on", "1"].contains(value?.lowercased() ?? "") }

    /// Names of the types whose attribute has this value; all that have the
    /// attribute when `value` is nil.
    public func types(with attribute: String, value: String?) -> [String] {
        typeNames.filter { type in rawAttribute(attribute, of: type).map { value == nil || $0 == value } ?? false }
    }

    public func rawAttribute(_ name: String, of type: String) -> String? {
        attributes[type]?.fields.first { $0.name == name }?.value
    }

    /// An attribute, with `%file%`, `%dir%`, `%name%`, `%suffix%` and
    /// `%base%` standing for parts of `file`, and commands in backquotes run.
    public func attribute(_ name: String, of type: String, file: String? = nil) -> String? {
        rawAttribute(name, of: type).map { Self.expand($0, file: file) }
    }

    public func attributes(of type: String, file: String? = nil) -> [DatabaseField] {
        attributes[type]?.fields.map { DatabaseField(name: $0.name, value: Self.expand($0.value, file: file)) } ?? []
    }

    /// The actions for a double click and the menu, the first is the default.
    public func actions(of type: String, file: String? = nil) -> [String] {
        (attribute("ACTIONS", of: type, file: file) ?? "").split { $0 == "," || $0.isBlank }.map(String.init)
    }

    static func expand(_ value: String, file: String?) -> String {
        guard let file, value.contains("%") || value.contains("`") else { return value }
        guard value.contains("`") else { return keywords(value, file, quoted: false) }
        var result = "", rest = Substring(value)
        while let open = rest.firstIndex(of: "`"), let close = rest[rest.index(after: open)...].firstIndex(of: "`") {
            result += keywords(String(rest[..<open]), file, quoted: false)
            result += output(of: keywords(String(rest[rest.index(after: open)..<close]), file, quoted: true))
            rest = rest[rest.index(after: close)...]
        }
        return result + keywords(String(rest), file, quoted: false)
    }

    private static func keywords(_ text: String, _ file: String, quoted: Bool) -> String {
        guard text.contains("%") else { return text }
        let name = (file as NSString).lastPathComponent
        // A leading dot does not start a suffix.
        let dot = name.dropFirst().lastIndex(of: ".")
        let directory = (file as NSString).deletingLastPathComponent
        let values = [
            "%file%": file, "%dir%": directory.isEmpty ? "." : directory, "%name%": name,
            "%suffix%": dot.map { String(name[name.index(after: $0)...]) } ?? "",
            "%base%": dot.map { String(name[..<$0]) } ?? name,
        ]
        var result = "", rest = Substring(text)
        while let percent = rest.firstIndex(of: "%") {
            result += rest[..<percent]
            rest = rest[percent...]
            if let (keyword, value) = values.first(where: { rest.hasPrefix($0.key) }) {
                // File names must not become shell code.
                result += quoted ? ShellQuoting.quote(value) : value
                rest = rest.dropFirst(keyword.count)
            } else {
                result += "%"
                rest = rest.dropFirst()
            }
        }
        return result + rest
    }

    private static func output(of command: String) -> String {
        // Not Foundation's Process: see ShortCommand.
        guard let result = ShortCommand.run("/bin/sh", ["-c", command], capture: true) else { return "" }
        var text = result.text
        while text.last?.isNewline == true { text.removeLast() }
        return text
    }
}
