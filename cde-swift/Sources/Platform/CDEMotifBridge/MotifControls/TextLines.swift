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
