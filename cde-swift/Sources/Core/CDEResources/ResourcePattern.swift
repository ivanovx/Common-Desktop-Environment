/// The name in a line of an X resource file (`Dtwm*icon.background`) and how
/// well it fits a resource, as Xrm decides it. No Foundation: dtlogin is one
/// of the users.
public struct ResourcePattern: Hashable, Sendable {
    public struct Component: Hashable, Sendable {
        public let name: String
        /// Bound with `.` to the level before it, not with `*`.
        public let isTight: Bool

        public init(name: String, isTight: Bool) { self.name = name; self.isTight = isTight }
    }

    public let components: [Component]

    public init(_ components: [Component]) { self.components = components }

    /// How well the pattern fits, level by level from the left: 0 for a
    /// level it skips, more for a name than for a class than for `?`, and
    /// more for `.` than for `*`. Nil when it does not fit. The better one
    /// of two comes later in lexicographic order. `names` and `classes` are
    /// of the same length and end with the resource itself.
    public func score(names: [String], classes: [String]) -> [Int]? {
        let count = names.count
        var known: [Int: [Int]?] = [:]

        /// The best for the levels from `level` on, with the components from `index` on.
        func search(_ index: Int, _ level: Int) -> [Int]? {
            if index == components.count { return level == count ? [] : nil }
            if level >= count { return nil }
            let key = index * (count + 1) + level
            if let result = known[key] { return result }
            let component = components[index]
            let isLast = index == components.count - 1
            var best: [Int]?
            // Only a loose component may skip levels.
            for target in level...(component.isTight ? level : count - 1) where !isLast || target == count - 1 {
                let kind: Int
                if component.name == names[target] { kind = 3 }
                else if component.name == classes[target] { kind = 2 }
                else if component.name == "?" { kind = 1 }
                else { continue }
                guard let rest = search(index + 1, target + 1) else { continue }
                let score = [Int](repeating: 0, count: target - level) + [kind * 2 + (component.isTight ? 1 : 0)] + rest
                if best.map({ $0.lexicographicallyPrecedes(score) }) ?? true { best = score }
            }
            known[key] = .some(best)
            return best
        }
        return search(0, 0)
    }
}
