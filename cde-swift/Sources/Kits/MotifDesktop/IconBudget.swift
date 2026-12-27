import DtPanelCore

/// Which icons to keep: the least recently used go first once all of them
/// take more than `limit` bytes. Those used in the last seconds stay, so a
/// window full of icons cannot push out what it is showing.
struct IconBudget {
    struct Entry {
        let bytes: Int
        var used: UInt64
    }
    let limit: Int
    private(set) var entries: [String: Entry] = [:]
    private(set) var total = 0
    static let grace: UInt64 = 5_000_000_000

    init(limit: Int) { self.limit = limit }

    mutating func touch(_ key: String, now: UInt64) { entries[key]?.used = now }

    /// Adds `key` and returns the keys to drop.
    mutating func add(_ key: String, bytes: Int, now: UInt64) -> [String] {
        if let old = entries.updateValue(Entry(bytes: bytes, used: now), forKey: key) { total -= old.bytes }
        total += bytes
        guard total > limit else { return [] }
        var dropped: [String] = []
        for (key, entry) in entries.sorted(by: { $0.value.used < $1.value.used }) {
            guard total > limit, now &- entry.used > Self.grace else { break }
            entries[key] = nil
            total -= entry.bytes
            dropped.append(key)
        }
        return dropped
    }
}
