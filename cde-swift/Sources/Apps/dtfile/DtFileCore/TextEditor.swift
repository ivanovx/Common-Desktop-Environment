/// A one-line text field without drawing: the text, a caret and a selection.
public struct TextEditor: Hashable, Sendable {
    public private(set) var characters: [Character]
    public private(set) var caret: Int
    /// The other end of the selection; equal to `caret` when nothing is selected.
    public private(set) var anchor: Int

    public init(_ text: String = "") {
        characters = Array(text)
        caret = characters.count
        anchor = caret
    }

    /// For renaming: the name is selected without its extension.
    public init(fileName: String, isDirectory: Bool) {
        self.init(fileName)
        anchor = 0
        if !isDirectory, let dot = characters.lastIndex(of: "."), dot > 0 { caret = dot }
    }

    public var text: String { String(characters) }
    public var selectedText: String { String(characters[selection]) }
    public var selection: Range<Int> { min(caret, anchor)..<max(caret, anchor) }

    public mutating func insert(_ string: String) {
        let added = string.filter { !$0.isNewline && $0 != "\0" }
        characters.replaceSubrange(selection, with: added)
        caret = selection.lowerBound + added.count
        anchor = caret
    }

    public mutating func backspace() {
        if selection.isEmpty, caret > 0 { anchor = caret - 1 }
        insert("")
    }

    public mutating func deleteForward() {
        if selection.isEmpty, caret < characters.count { anchor = caret + 1 }
        insert("")
    }

    public mutating func move(to position: Int, extending: Bool = false) {
        caret = max(0, min(characters.count, position))
        if !extending { anchor = caret }
    }

    public mutating func left(extending: Bool = false) {
        move(to: !extending && !selection.isEmpty ? selection.lowerBound : caret - 1, extending: extending)
    }

    public mutating func right(extending: Bool = false) {
        move(to: !extending && !selection.isEmpty ? selection.upperBound : caret + 1, extending: extending)
    }

    public mutating func home(extending: Bool = false) { move(to: 0, extending: extending) }
    public mutating func end(extending: Bool = false) { move(to: characters.count, extending: extending) }

    public mutating func selectAll() {
        anchor = 0
        caret = characters.count
    }
}
