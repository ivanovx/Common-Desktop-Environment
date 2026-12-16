import Foundation

/// Тип на редакцията – за обединяване на последователно писане в една стъпка за Undo.
enum EditKind { case typing, backspace, forwardDelete, other }

struct EditRecord {
    var location: Int
    var removed: [Unicode.Scalar]
    var inserted: [Unicode.Scalar]
    var cursorBefore: Int
    var cursorAfter: Int
    var revisionBefore: Int
    var revisionAfter: Int
    var kind: EditKind
}

/// Замества `DtEditor` уиджета: текстов буфер, курсор, селекция, Undo/Redo, клипборд,
/// Insert/Overstrike и операциите от менюто Edit (Cut, Copy, Paste, Clear, Delete, Select All).
public final class TextDocument {
    public private(set) var scalars: [Unicode.Scalar] = [] { didSet { version &+= 1 } }
    /// Увеличава се при всяка промяна на текста (за кеширане на разположението).
    public private(set) var version = 0
    /// Позиция на курсора (индекс между символите, 0...count).
    public private(set) var cursor = 0
    /// Котва на селекцията; селекцията е между `anchor` и `cursor`.
    public private(set) var anchor: Int?
    public var overstrike = false
    public var viewOnly = false
    public var encoding: TextEncoding = .utf8

    private var undoStack: [EditRecord] = []
    private var redoStack: [EditRecord] = []
    private var revision = 0
    private var savedRevision = 0
    private var nextRevision = 1
    /// След запис (или Undo/Redo) следващата редакция не се обединява с предишната.
    private var canCoalesce = true

    /// Клипбордът се споделя между документите в процеса (един прозор = един документ).
    public static var clipboard = ""

    public init(text: String = "") { scalars = Array(text.unicodeScalars) }

    // MARK: Съдържание

    public var count: Int { scalars.count }
    public var text: String { String(String.UnicodeScalarView(scalars)) }

    /// Заменя всичко и нулира Undo и „modified“ (DtEditorSetContents).
    public func setContents(_ s: String) {
        scalars = Array(s.unicodeScalars)
        cursor = 0; anchor = nil
        undoStack = []; redoStack = []
        revision = 0; savedRevision = 0; nextRevision = 1
    }

    /// Има ли незаписани промени (DtEditorCheckForUnsavedChanges).
    public var modified: Bool { revision != savedRevision }
    public func markSaved() { savedRevision = revision; canCoalesce = false }

    // MARK: Селекция

    public var selection: Range<Int>? {
        guard let a = anchor, a != cursor else { return nil }
        return min(a, cursor)..<max(a, cursor)
    }
    public var hasSelection: Bool { selection != nil }
    public var selectedText: String {
        guard let r = selection else { return "" }
        return String(String.UnicodeScalarView(scalars[r]))
    }

    public func selectAll() { anchor = 0; cursor = count }
    public func clearSelectionMark() { anchor = nil }

    public func select(_ range: Range<Int>) {
        anchor = range.lowerBound
        cursor = range.upperBound
    }

    public func setCursor(_ pos: Int, extendSelection: Bool = false) {
        if extendSelection { if anchor == nil { anchor = cursor } } else { anchor = nil }
        cursor = max(0, min(pos, count))
    }

    // MARK: Редове

    /// Начало на логическия ред (след предходния '\n') за позиция.
    public func lineStart(_ pos: Int) -> Int {
        var i = min(pos, count)
        while i > 0 && scalars[i - 1] != "\n" { i -= 1 }
        return i
    }

    public func lineEnd(_ pos: Int) -> Int {
        var i = min(pos, count)
        while i < count && scalars[i] != "\n" { i += 1 }
        return i
    }

    /// 1-базирани ред и колона на позиция.
    public func lineAndColumn(_ pos: Int) -> (line: Int, column: Int) {
        let p = min(pos, count)
        var line = 1
        for i in 0..<p where scalars[i] == "\n" { line += 1 }
        return (line, p - lineStart(p) + 1)
    }

    public var lineCount: Int { scalars.reduce(1) { $0 + ($1 == "\n" ? 1 : 0) } }

    /// Позиция на 1-базиран ред (ограничава се до последния).
    public func offset(ofLine line: Int) -> Int {
        var l = 1, i = 0
        while l < line && i < count {
            if scalars[i] == "\n" { l += 1 }
            i += 1
        }
        return i
    }

    // MARK: Ядро на редакциите

    @discardableResult
    func apply(location: Int, removeLength: Int, insert: [Unicode.Scalar], kind: EditKind,
               cursorAfter: Int? = nil) -> Bool {
        guard !viewOnly else { return false }
        let loc = max(0, min(location, count))
        let len = max(0, min(removeLength, count - loc))
        if len == 0 && insert.isEmpty { return false }
        let removed = Array(scalars[loc..<loc + len])
        let before = cursor
        scalars.replaceSubrange(loc..<loc + len, with: insert)
        let after = cursorAfter ?? (loc + insert.count)
        cursor = after
        anchor = nil

        let revBefore = revision
        let revAfter = nextRevision
        nextRevision += 1
        revision = revAfter
        redoStack = []

        // обединяване на последователно писане/триене
        let allowMerge = canCoalesce
        canCoalesce = true
        if allowMerge, kind != .other, var last = undoStack.last, last.kind == kind {
            switch kind {
            case .typing where last.removed.isEmpty && last.location + last.inserted.count == loc
                && removed.isEmpty && !insert.contains("\n"):
                last.inserted += insert
                last.cursorAfter = after; last.revisionAfter = revAfter
                undoStack[undoStack.count - 1] = last
                return true
            case .backspace where last.inserted.isEmpty && loc + len == last.location:
                last.location = loc
                last.removed = removed + last.removed
                last.cursorAfter = after; last.revisionAfter = revAfter
                undoStack[undoStack.count - 1] = last
                return true
            case .forwardDelete where last.inserted.isEmpty && loc == last.location:
                last.removed += removed
                last.cursorAfter = after; last.revisionAfter = revAfter
                undoStack[undoStack.count - 1] = last
                return true
            default: break
            }
        }
        undoStack.append(EditRecord(location: loc, removed: removed, inserted: insert, cursorBefore: before,
                                    cursorAfter: after, revisionBefore: revBefore, revisionAfter: revAfter, kind: kind))
        return true
    }

    // MARK: Операции на потребителя

    /// Въвеждане на текст: замества селекцията; в режим Overstrike презаписва (но не над нов ред).
    public func insert(_ s: String) {
        guard !s.isEmpty, !viewOnly else { return }
        let new = Array(s.unicodeScalars)
        if let r = selection {
            apply(location: r.lowerBound, removeLength: r.count, insert: new, kind: .other)
        } else if overstrike && cursor < count && scalars[cursor] != "\n" {
            let n = min(new.count, lineEnd(cursor) - cursor)
            apply(location: cursor, removeLength: n, insert: new, kind: .other)
        } else {
            apply(location: cursor, removeLength: 0, insert: new, kind: .typing)
        }
    }

    public func deleteBackward() {
        if let r = selection { apply(location: r.lowerBound, removeLength: r.count, insert: [], kind: .other); return }
        guard cursor > 0 else { return }
        apply(location: cursor - 1, removeLength: 1, insert: [], kind: .backspace)
    }

    public func deleteForward() {
        if let r = selection { apply(location: r.lowerBound, removeLength: r.count, insert: [], kind: .other); return }
        guard cursor < count else { return }
        apply(location: cursor, removeLength: 1, insert: [], kind: .forwardDelete)
    }

    /// Edit > Delete: премахва селекцията без клипборд.
    public func deleteSelection() {
        guard let r = selection else { return }
        apply(location: r.lowerBound, removeLength: r.count, insert: [], kind: .other)
    }

    /// Edit > Clear: заменя селекцията с интервали (редовете остават).
    public func clearSelection() {
        guard let r = selection else { return }
        let blanks = scalars[r].map { $0 == "\n" ? "\n" : " " as Unicode.Scalar }
        apply(location: r.lowerBound, removeLength: r.count, insert: blanks, kind: .other, cursorAfter: r.lowerBound)
    }

    public func copy() { if hasSelection { Self.clipboard = selectedText } }
    public func cut() { guard hasSelection, !viewOnly else { return }; copy(); deleteSelection() }
    public func paste() { guard !Self.clipboard.isEmpty else { return }; insertReplacingOverstrike(Self.clipboard) }

    private func insertReplacingOverstrike(_ s: String) {
        // постави винаги вмъква (без Overstrike), като Motif текста
        let new = Array(s.unicodeScalars)
        if let r = selection { apply(location: r.lowerBound, removeLength: r.count, insert: new, kind: .other) }
        else { apply(location: cursor, removeLength: 0, insert: new, kind: .other) }
    }

    /// Вмъква текст на курсора като една редакция (Include File).
    public func insertBlock(_ s: String) { insertReplacingOverstrike(s) }

    // MARK: Undo / Redo

    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }

    public func undo() {
        guard let e = undoStack.popLast() else { return }
        scalars.replaceSubrange(e.location..<e.location + e.inserted.count, with: e.removed)
        cursor = e.cursorBefore; anchor = nil
        revision = e.revisionBefore
        canCoalesce = false
        redoStack.append(e)
    }

    public func redo() {
        guard let e = redoStack.popLast() else { return }
        scalars.replaceSubrange(e.location..<e.location + e.removed.count, with: e.inserted)
        cursor = e.cursorAfter; anchor = nil
        revision = e.revisionAfter
        canCoalesce = false
        undoStack.append(e)
    }

    // MARK: Търсене и замяна (Find/Change)

    /// Търси от курсора (след селекцията при напред, преди нея при назад) и селектира намереното.
    @discardableResult
    public func find(_ pattern: String, forward: Bool = true, caseSensitive: Bool = true, wrap: Bool = true) -> Bool {
        let pat = Array(pattern.unicodeScalars)
        guard !pat.isEmpty, pat.count <= count else { return false }
        func eq(_ a: Unicode.Scalar, _ b: Unicode.Scalar) -> Bool {
            if a == b { return true }
            guard !caseSensitive else { return false }
            return String(a).lowercased() == String(b).lowercased()
        }
        func matches(at i: Int) -> Bool {
            for j in 0..<pat.count where !eq(scalars[i + j], pat[j]) { return false }
            return true
        }
        let last = count - pat.count
        let sel = selection
        if forward {
            let start = sel?.upperBound ?? cursor
            let ranges: [ClosedRange<Int>] = wrap ? [start...max(start, last), 0...min(start, last)]
                                                    : [start...max(start, last)]
            for r in ranges where r.lowerBound <= last {
                for i in r.lowerBound...min(r.upperBound, last) where matches(at: i) { select(i..<i + pat.count); return true }
            }
        } else {
            let start = (sel?.lowerBound ?? cursor) - 1
            var order = Array(stride(from: min(start, last), through: 0, by: -1))
            if wrap { order += Array(stride(from: last, to: max(start, -1), by: -1)) }
            for i in order where i >= 0 && matches(at: i) { select(i..<i + pat.count); return true }
        }
        return false
    }

    /// Change: ако селекцията съвпада с `pattern`, я замества с `replacement`.
    @discardableResult
    public func change(_ pattern: String, to replacement: String, caseSensitive: Bool = true) -> Bool {
        guard let r = selection else { return false }
        let sel = selectedText
        let same = caseSensitive ? sel == pattern : sel.lowercased() == pattern.lowercased()
        guard same else { return false }
        apply(location: r.lowerBound, removeLength: r.count, insert: Array(replacement.unicodeScalars), kind: .other)
        return true
    }

    /// Change All: замества всички срещания (една стъпка Undo); връща броя.
    @discardableResult
    public func changeAll(_ pattern: String, to replacement: String, caseSensitive: Bool = true) -> Int {
        guard !pattern.isEmpty, !viewOnly else { return 0 }
        let opts: String.CompareOptions = caseSensitive ? [] : [.caseInsensitive]
        let whole = text
        var result = "", n = 0
        var search = whole.startIndex..<whole.endIndex
        while let r = whole.range(of: pattern, options: opts, range: search) {
            result += whole[search.lowerBound..<r.lowerBound] + replacement
            n += 1
            search = r.upperBound..<whole.endIndex
        }
        guard n > 0 else { return 0 }
        result += whole[search]
        apply(location: 0, removeLength: count, insert: Array(result.unicodeScalars), kind: .other, cursorAfter: 0)
        return n
    }
}
