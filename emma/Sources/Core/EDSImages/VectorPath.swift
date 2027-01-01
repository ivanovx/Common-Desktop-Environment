/// The outline of an SVG `<path>`: the absolute commands M, L, H, V, Q, C
/// and Z, which is what the logos of the desktop are drawn with.
public struct VectorPath: Equatable, Sendable {
    public struct Point: Equatable, Sendable {
        public var x: Double, y: Double

        public init(_ x: Double, _ y: Double) { (self.x, self.y) = (x, y) }
    }

    public enum Element: Equatable, Sendable {
        case move(Point), line(Point), curve(Point, Point, Point), close
    }

    public private(set) var elements: [Element] = []
    /// Overlapping parts are holes (`fill-rule="evenodd"`).
    public var isEvenOdd: Bool

    /// Nil when `data` has a command or a number that is not understood.
    public init?(data: String, isEvenOdd: Bool = false) {
        self.isEvenOdd = isEvenOdd
        var command: Character?, numbers: [Double] = [], digits = ""
        var start = Point(0, 0), current = Point(0, 0)

        func endNumber() -> Bool {
            guard !digits.isEmpty else { return true }
            guard let value = Double(digits) else { return false }
            numbers.append(value)
            digits = ""
            return true
        }
        func endCommand() -> Bool {
            guard endNumber() else { return false }
            guard let command else { return numbers.isEmpty }
            let count = switch command { case "H", "V": 1; case "M", "L": 2; case "Q": 4; case "C": 6; default: 0 }
            guard count > 0 else {
                elements.append(.close)
                current = start
                return numbers.isEmpty
            }
            guard !numbers.isEmpty, numbers.count.isMultiple(of: count) else { return false }
            for first in stride(from: 0, to: numbers.count, by: count) {
                func point(_ index: Int) -> Point { Point(numbers[first + index], numbers[first + index + 1]) }
                switch command {
                case "M" where first == 0:
                    start = point(0)
                    current = start
                    elements.append(.move(start))
                    continue
                case "H": current.x = numbers[first]
                case "V": current.y = numbers[first]
                case "Q":
                    // The cubic curve of the same shape: Cairo has only those.
                    let from = current, control = point(0)
                    current = point(2)
                    func toward(_ end: Point) -> Point {
                        Point(end.x + (control.x - end.x) * 2 / 3, end.y + (control.y - end.y) * 2 / 3)
                    }
                    elements.append(.curve(toward(from), toward(current), current))
                    continue
                case "C":
                    current = point(4)
                    elements.append(.curve(point(0), point(2), current))
                    continue
                default: current = point(0)
                }
                elements.append(.line(current))
            }
            numbers = []
            return true
        }

        for character in data {
            switch character {
            case "M", "L", "H", "V", "Q", "C", "Z":
                guard endCommand() else { return nil }
                command = character
            case " ", ",", "\n", "\r", "\t":
                guard endNumber() else { return nil }
            case "-" where !digits.isEmpty:
                guard endNumber() else { return nil }
                digits = "-"
            case "0"..."9", ".", "-": digits.append(character)
            default: return nil
            }
        }
        guard endCommand() else { return nil }
    }

    /// The corners of the box around the outline and its control points.
    public var bounds: (least: Point, greatest: Point)? {
        let points = elements.flatMap { element -> [Point] in
            switch element {
            case .move(let point), .line(let point): [point]
            case .curve(let a, let b, let c): [a, b, c]
            case .close: []
            }
        }
        guard let first = points.first else { return nil }
        return points.reduce((first, first)) { box, point in
            (Point(min(box.0.x, point.x), min(box.0.y, point.y)), Point(max(box.1.x, point.x), max(box.1.y, point.y)))
        }
    }
}
