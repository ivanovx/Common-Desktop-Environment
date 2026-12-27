/// The notifications that are open, the newest last. Numbers are not used
/// again; 0 is not one.
public struct NotificationList: Sendable {
    public private(set) var items: [DesktopNotification] = []
    private var lastID: UInt32 = 0
    /// More than this and the oldest leaves.
    public static let limit = 20

    public init() {}

    /// Adds `item`, or puts it in the place of number `replacing`. Returns
    /// its number and the one that had to leave.
    public mutating func add(_ item: DesktopNotification, replacing: UInt32 = 0) -> (id: UInt32, evicted: UInt32?) {
        var item = item
        if let index = items.firstIndex(where: { $0.id == replacing }) {
            item.id = replacing
            items[index] = item
            return (replacing, nil)
        }
        lastID = lastID == .max ? 1 : lastID + 1
        item.id = lastID
        items.append(item)
        return (item.id, items.count > Self.limit ? items.removeFirst().id : nil)
    }

    public mutating func remove(_ id: UInt32) -> Bool {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return false }
        items.remove(at: index)
        return true
    }

    public subscript(id: UInt32) -> DesktopNotification? { items.first { $0.id == id } }
}
