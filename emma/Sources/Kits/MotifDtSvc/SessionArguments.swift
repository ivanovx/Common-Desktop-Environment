public extension Array where Element == String {
    /// The session manager adds its own -session.
    func removingSession() -> [String] {
        var result: [String] = [], skip = false
        for word in self {
            if skip { skip = false; continue }
            if word == "-session" { skip = true; continue }
            result.append(word)
        }
        return result
    }
}
