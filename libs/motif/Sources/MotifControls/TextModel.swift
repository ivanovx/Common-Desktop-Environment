/// Text with a caret and a selection, shared by the one-line field and the
/// text area. Positions count characters.
public struct TextModel: Equatable, Sendable {
    public private(set) var characters: [Character]
    public private(set) var caret: Int
    /// The other end of the selection.
    public private(set) var anchor: Int
    /// Longer input is refused (XmNmaxLength); nil for no limit.
    public var maximumLength: Int?

    public init(_ text: String = "", maximumLength: Int? = nil) {
        characters = Array(text)
        caret = characters.count
        anchor = caret
        self.maximumLength = maximumLength
    }

    public var text: String { String(characters) }
    public var selection: Range<Int> { min(caret, anchor)..<max(caret, anchor) }
    public var selectedText: String { String(characters[selection]) }

    public mutating func replaceAll(_ text: String) {
        characters = Array(text)
        caret = characters.count
        anchor = caret
    }

    /// Typing and pasting; the selection goes away first.
    public mutating func insert(_ text: String) {
        deleteSelection()
        var new = Array(text)
        if let maximumLength { new = Array(new.prefix(max(0, maximumLength - characters.count))) }
        characters.insert(contentsOf: new, at: caret)
        caret += new.count
        anchor = caret
    }

    @discardableResult
    public mutating func deleteSelection() -> Bool {
        let range = selection
        guard !range.isEmpty else { return false }
        characters.removeSubrange(range)
        caret = range.lowerBound
        anchor = caret
        return true
    }

    public mutating func deleteBackward() {
        guard !deleteSelection(), caret > 0 else { return }
        characters.remove(at: caret - 1)
        caret -= 1
        anchor = caret
    }

    public mutating func deleteForward() {
        guard !deleteSelection(), caret < characters.count else { return }
        characters.remove(at: caret)
    }

    /// Moves the caret; `extending` keeps the other end of the selection.
    public mutating func move(to position: Int, extending: Bool = false) {
        caret = min(max(0, position), characters.count)
        if !extending { anchor = caret }
    }

    public mutating func moveLeft(extending: Bool = false) {
        move(to: !extending && !selection.isEmpty ? selection.lowerBound : caret - 1, extending: extending)
    }

    public mutating func moveRight(extending: Bool = false) {
        move(to: !extending && !selection.isEmpty ? selection.upperBound : caret + 1, extending: extending)
    }

    public mutating func selectAll() { (anchor, caret) = (0, characters.count) }

    public mutating func selectWord(at position: Int) {
        guard !characters.isEmpty else { return }
        let middle = min(max(0, position), characters.count - 1)
        func isWord(_ index: Int) -> Bool { characters[index].isLetter || characters[index].isNumber || characters[index] == "_" }
        guard isWord(middle) else { return (anchor, caret) = (middle, middle + 1) }
        var first = middle, last = middle
        while first > 0, isWord(first - 1) { first -= 1 }
        while last + 1 < characters.count, isWord(last + 1) { last += 1 }
        (anchor, caret) = (first, last + 1)
    }
}

/// The lines in which a text area shows its text.
public struct TextLines: Equatable, Sendable {
    /// Character ranges without the newline.
    public private(set) var lines: [Range<Int>]

    /// `columns` cuts long lines at a space when there is one; nil shows
    /// them whole. The font of a text area has a fixed width.
    public init(_ characters: [Character], columns: Int? = nil) {
        lines = []
        var start = 0
        for index in 0...characters.count where index == characters.count || characters[index].isNewline {
            add(start..<index, characters, columns: columns)
            start = index + 1
        }
    }

    private mutating func add(_ paragraph: Range<Int>, _ characters: [Character], columns: Int?) {
        var rest = paragraph
        if let columns, columns > 0 {
            while rest.count > columns {
                let limit = rest.lowerBound + columns
                let space = characters[rest.lowerBound...limit].lastIndex(of: " ")
                let end = space.map { $0 + 1 } ?? limit
                lines.append(rest.lowerBound..<min(end, rest.upperBound))
                rest = min(end, rest.upperBound)..<rest.upperBound
            }
        }
        lines.append(rest)
    }

    /// Line and column of a position. A position at a soft break belongs to
    /// the line that starts there.
    public func place(of position: Int) -> (line: Int, column: Int) {
        var low = 0, high = lines.count - 1
        while low < high {
            let middle = (low + high + 1) / 2
            if lines[middle].lowerBound <= position { low = middle } else { high = middle - 1 }
        }
        return (low, min(position, lines[low].upperBound) - lines[low].lowerBound)
    }

    public func position(line: Int, column: Int) -> Int {
        guard line >= 0 else { return 0 }
        guard line < lines.count else { return lines.last?.upperBound ?? 0 }
        return min(lines[line].lowerBound + max(0, column), lines[line].upperBound)
    }
}
