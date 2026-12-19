// DATA_CRITERIA and DATA_ATTRIBUTES: what kind of thing a file or a buffer
// is, and what can be done with it (DtSvc Dts.c, DtsMM.c, DtsDb.c).

import Foundation

/// Terms joined by `&` and `|`, each of which `!` can negate. Read from left
/// to right and left as soon as the answer is known, as DtSvc does it.
struct Condition<Operand: Equatable & Sendable>: Equatable, Sendable {
    struct Term: Equatable, Sendable {
        var negated: Bool
        var operand: Operand
        /// The sign after the term; nil after the last one.
        var join: Character?
    }
    var terms: [Term]

    init(_ text: String, separators: (String) -> [String.Index] = Condition.allSeparators,
         _ operand: (String) -> Operand) {
        terms = []
        var start = text.startIndex
        for end in separators(text) + [text.endIndex] {
            var part = String(text[start..<end]).trimmedBlanks
            let negated = part.hasPrefix("!") && part.count > 1
            if negated { part = String(part.dropFirst()).trimmedBlanks }
            let join = end < text.endIndex ? text[end] : nil
            terms.append(Term(negated: negated, operand: operand(part), join: join))
            if end < text.endIndex { start = text.index(after: end) }
        }
    }

    static func allSeparators(_ text: String) -> [String.Index] { text.indices.filter { text[$0] == "&" || text[$0] == "|" } }

    func evaluate(_ test: (Operand) -> Bool) -> Bool {
        var result = false
        for term in terms {
            result = test(term.operand) != term.negated
            if (term.join == "&") != result { break }
        }
        return result
    }

    /// The only term, when it is a plain one.
    var single: Operand? { terms.count == 1 && !terms[0].negated ? terms[0].operand : nil }
}

/// `CONTENT offset type data`.
struct ContentTest: Equatable, Sendable {
    enum Data: Equatable, Sendable { case bytes([UInt8]), fileName(String), never }
    var offset: Int
    var kind: String
    var data: Data

    init(_ text: String) {
        let (offset, rest) = text.keywordAndValue, (kind, value) = rest.keywordAndValue
        self.offset = Int(offset) ?? 0
        self.kind = kind
        func numbers(_ size: Int) -> Data {
            var bytes: [UInt8] = []
            for word in value.split(whereSeparator: \.isBlank) {
                let number = UInt64(truncatingIfNeeded: strtoll(String(word), nil, 0))
                bytes += (0..<size).reversed().map { UInt8(truncatingIfNeeded: number >> UInt64(8 * $0)) }
            }
            return bytes.isEmpty ? .never : .bytes(bytes)
        }
        switch kind {
        case "string": data = value.isEmpty ? .never : .bytes(Array(value.utf8))
        case "byte": data = numbers(1)
        case "short": data = numbers(2)
        case "long": data = numbers(4)
        case "filename": data = .fileName(value)
        default: data = .never
        }
    }

    static func isTest(_ text: String) -> Bool {
        var text = text.trimmedBlanks
        if text.hasPrefix("!") { text = String(text.dropFirst()).trimmedBlanks }
        let (offset, rest) = text.keywordAndValue
        return Int(offset) != nil && ["string", "byte", "short", "long", "filename"].contains(rest.keywordAndValue.0)
    }

    var length: Int {
        switch data {
        case .bytes(let bytes): bytes.count
        case .fileName(let name): name.utf8.count
        case .never: 0
        }
    }
}

/// One DATA_CRITERIA, or the one that stands for an ACTION.
struct DataCriteria: Equatable, Sendable {
    var name: String
    var typeName: String
    var path: Condition<Glob>?
    var namePattern: Condition<Glob>?
    var mode: Condition<String>?
    var linkPath: Condition<Glob>?
    var linkName: Condition<Glob>?
    var content: Condition<ContentTest>?
    var isSynthetic = false

    init(record: DatabaseRecord) {
        func globs(_ field: String) -> Condition<Glob>? {
            guard let text = record[field], !text.isEmpty, text != "*" else { return nil }
            return Condition(text) { Glob($0) }
        }
        name = record.name
        typeName = record["DATA_ATTRIBUTES_NAME"] ?? record.name
        path = globs("PATH_PATTERN")
        namePattern = globs("NAME_PATTERN")
        linkPath = globs("LINK_PATH")
        linkName = globs("LINK_NAME")
        if let text = record["MODE"], !text.isEmpty { mode = Condition(text) { $0 } }
        if let text = record["CONTENT"], !text.isEmpty {
            // "&" can be part of a string: it only counts before another test.
            content = Condition(text, separators: { text in
                Condition<Glob>.allSeparators(text).filter { ContentTest.isTest(String(text[text.index(after: $0)...])) }
            }, { ContentTest($0) })
        }
    }

    init(action: String) {
        name = action
        typeName = action
        // The name is compared as it is.
        namePattern = nil
        mode = Condition("fx") { $0 }
        isSynthetic = true
    }

    // MARK: order (`sfe`)

    private var category: Int {
        switch (path != nil || namePattern != nil, content != nil) {
        case (true, true): 1
        case (true, false): 2
        case (false, true): 3
        case (false, false): 4
        }
    }
    private var fieldCount: Int {
        [path != nil, namePattern != nil, mode != nil, linkPath != nil, linkName != nil, content != nil].filter { $0 }.count
    }
    private var modeLetters: Int {
        mode.map { $0.terms.reduce(0) { $0 + $1.operand.filter { "fcbdlrwx".contains($0) }.count } } ?? 0
    }

    /// More specific patterns first; a pattern goes before none.
    private static func compare(_ a: Condition<Glob>?, _ b: Condition<Glob>?) -> Bool? {
        guard let x = a?.terms.first?.operand, let y = b?.terms.first?.operand else {
            return a == nil && b == nil ? nil : a != nil
        }
        if x.front != y.front { return x.front > y.front }
        if x.vagueness != y.vagueness { return x.vagueness < y.vagueness }
        if x.literals != y.literals { return x.literals > y.literals }
        return nil
    }

    private static func compareContent(_ a: ContentTest?, _ b: ContentTest?) -> Bool? {
        guard let a, let b else { return nil }
        if a.kind != b.kind { return a.kind < b.kind }
        if a.length != b.length { return a.length > b.length }
        if a.offset != b.offset { return a.offset < b.offset }
        return nil
    }

    static func precedes(_ a: DataCriteria, _ b: DataCriteria) -> Bool {
        if a.category != b.category { return a.category < b.category }
        if a.category <= 2 {
            if let order = compare(a.path, b.path) ?? compare(a.namePattern, b.namePattern) { return order }
        }
        if a.category == 1 || a.category == 3 {
            if let order = compareContent(a.content?.terms.first?.operand, b.content?.terms.first?.operand) { return order }
        }
        if a.fieldCount != b.fieldCount { return a.fieldCount > b.fieldCount }
        if a.modeLetters != b.modeLetters { return a.modeLetters > b.modeLetters }
        return a.name.utf8.count < b.name.utf8.count
    }
}

/// What is asked about. Reads the file only when a criterion looks into it.
private final class Subject {
    let path: String?
    let name: String?
    let status: stat?
    let link: String?
    private let buffer: [UInt8]?
    private var handle: Int32 = -1

    init(path: String) {
        self.path = path
        name = (path as NSString).lastPathComponent
        status = fileStatus(path) ?? linkStatus(path)
        link = linkStatus(path)?.kind == S_IFLNK ? try? FileManager.default.destinationOfSymbolicLink(atPath: path) : nil
        buffer = nil
    }

    init(buffer: [UInt8], name: String?) {
        path = nil
        self.name = name
        status = nil
        link = nil
        self.buffer = buffer
    }

    deinit { if handle >= 0 { close(handle) } }

    func bytes(at offset: Int, count: Int) -> [UInt8]? {
        if let buffer {
            let start = offset < 0 ? buffer.count + offset : offset
            return start >= 0 && start + count <= buffer.count ? Array(buffer[start..<start + count]) : nil
        }
        guard let path, let status, status.isRegular else { return nil }
        let start = offset < 0 ? Int(status.st_size) + offset : offset
        guard start >= 0, start + count <= Int(status.st_size) else { return nil }
        if handle < 0 { handle = open(path, O_RDONLY | O_CLOEXEC | O_NONBLOCK) }
        guard handle >= 0 else { return nil }
        var result = [UInt8](repeating: 0, count: count)
        return pread(handle, &result, count, off_t(start)) == count ? result : nil
    }

    func has(mode letters: String) -> Bool {
        guard let status else { return path == nil }
        return letters.allSatisfy { letter in
            switch letter {
            case "f": status.isRegular
            case "d": status.isDirectory
            case "c": status.kind == S_IFCHR
            case "b": status.kind == S_IFBLK
            case "l": link != nil
            case "r": status.st_mode & 0o444 != 0
            case "w": status.st_mode & 0o222 != 0
            case "x": status.st_mode & 0o111 != 0
            case "u": status.st_mode & mode_t(S_ISUID) != 0
            case "g": status.st_mode & mode_t(S_ISGID) != 0
            default: false
            }
        }
    }

    func has(_ test: ContentTest) -> Bool {
        switch test.data {
        case .bytes(let expected): return bytes(at: test.offset, count: expected.count) == expected
        case .fileName(let name):
            guard let path, let status, status.isDirectory else { return false }
            return fileExists(path + "/" + name)
        case .never: return false
        }
    }

    func satisfies(_ criteria: DataCriteria) -> Bool {
        func matches(_ condition: Condition<Glob>?, _ text: String?) -> Bool {
            guard let condition else { return true }
            guard let text else { return false }
            return condition.evaluate { $0.matches(text) }
        }
        return (!criteria.isSynthetic || criteria.name == name)
            && matches(criteria.path, path ?? name) && matches(criteria.namePattern, name)
            && (criteria.mode.map { $0.evaluate(has(mode:)) } ?? true)
            && matches(criteria.linkPath, link) && matches(criteria.linkName, link.map { ($0 as NSString).lastPathComponent })
            && (criteria.content.map { $0.evaluate(has) } ?? true)
    }
}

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
    public func isKnown(_ type: String) -> Bool { attributes[type] != nil }
    /// A type that stands for an action.
    public func isAction(_ type: String) -> Bool { Self.isTrue(rawAttribute("IS_ACTION", of: type)) }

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
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", command]
        process.standardOutput = pipe
        process.standardInput = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        var text = String(decoding: data, as: UTF8.self)
        while text.last?.isNewline == true { text.removeLast() }
        return text
    }
}
