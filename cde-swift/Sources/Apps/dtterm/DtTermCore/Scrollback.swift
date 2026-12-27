/// The lines that left the top of the screen, oldest first: a ring, so a
/// full one drops its oldest line without moving the others.
struct Scrollback: Sendable {
    struct Line: Sendable {
        var cells: [TerminalCell]
        /// The text goes on in the next line.
        var isWrapped: Bool
    }

    let limit: Int
    private var lines: [Line] = []
    /// Where the oldest line is once the ring is full.
    private var head = 0

    init(limit: Int) { self.limit = max(0, limit) }

    var count: Int { lines.count }

    subscript(index: Int) -> Line {
        let position = head + index
        return lines[position < lines.count ? position : position - lines.count]
    }

    /// Adds a line and returns the cells of the one that had to go, if any;
    /// the caller can use their memory again.
    mutating func append(_ line: Line) -> [TerminalCell]? {
        guard limit > 0 else { return line.cells }
        guard lines.count == limit else {
            lines.append(line)
            return nil
        }
        var line = line
        swap(&lines[head], &line)
        head = head + 1 == limit ? 0 : head + 1
        return line.cells
    }

    /// Keeps the newest lines of `new` that fit; returns how many did not.
    mutating func replace(with new: ArraySlice<Line>) -> Int {
        lines = Array(new.suffix(limit))
        head = 0
        return new.count - lines.count
    }

    mutating func removeAll() {
        lines.removeAll()
        head = 0
    }
}
