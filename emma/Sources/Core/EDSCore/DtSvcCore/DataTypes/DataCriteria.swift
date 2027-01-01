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
