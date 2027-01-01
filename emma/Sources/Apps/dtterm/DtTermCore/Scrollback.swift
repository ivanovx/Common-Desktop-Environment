/// The lines that left the top of the screen, oldest first: a ring, so a
/// full one drops its oldest line without moving the others.
struct Scrollback: Sendable {
    struct Line: Sendable {
        /// Up to the last one that is not blank: most lines are short, and
        /// there are thousands of them.
        let cells: [TerminalCell]
        /// The text goes on in the next line.
        let isWrapped: Bool

        init(_ row: [TerminalCell], isWrapped: Bool, blank: TerminalCell) {
            var count = row.count
            if !isWrapped { while count > 0, row[count - 1] == blank { count -= 1 } }
            cells = Array(row[..<count])
            self.isWrapped = isWrapped
        }
    }

    let limit: Int
    private var lines: [Line] = []
    /// Where the oldest line is once the ring is full.
    private var head = 0

    /// How many lines the ring has lost since the start.
    private(set) var dropped = 0

    init(limit: Int) { self.limit = max(0, limit) }

    var count: Int { lines.count }

    subscript(index: Int) -> Line {
        let position = head + index
        return lines[position < lines.count ? position : position - lines.count]
    }

    /// Adds a copy of `row`.
    mutating func append(_ row: [TerminalCell], isWrapped: Bool, blank: TerminalCell) {
        guard limit > 0 else { dropped += 1; return }
        let line = Line(row, isWrapped: isWrapped, blank: blank)
        guard lines.count == limit else { return lines.append(line) }
        dropped += 1
        lines[head] = line
        head = head + 1 == limit ? 0 : head + 1
    }

    /// Keeps the newest lines of `new` that fit; returns how many did not.
    mutating func replace(with new: ArraySlice<Line>) -> Int {
        lines = Array(new.suffix(limit))
        head = 0
        return new.count - lines.count
    }

    mutating func removeAll() {
        dropped += lines.count
        lines.removeAll()
        head = 0
    }
}
