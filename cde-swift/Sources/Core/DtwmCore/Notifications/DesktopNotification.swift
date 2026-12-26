// A notification of org.freedesktop.Notifications and the list of those on
// the screen, without D-Bus and X11.

public struct DesktopNotification: Equatable, Sendable {
    public enum Urgency: Int, Sendable { case low = 0, normal, critical }
    /// Why it went away, as the protocol numbers it.
    public enum CloseReason: UInt32, Sendable { case expired = 1, dismissed, closed }

    public struct Action: Equatable, Sendable {
        public let key: String
        public let label: String
        public init(key: String, label: String) { self.key = key; self.label = label }
    }

    public var id: UInt32 = 0
    public var application = ""
    public var icon = ""
    public var summary = ""
    /// Plain text: the markup is gone.
    public var body = ""
    /// The ones with a button; the "default" one is a click on the text.
    public var actions: [Action] = []
    public var hasDefaultAction = false
    public var urgency = Urgency.normal
    /// Milliseconds; -1 leaves it to the server, 0 means never.
    public var timeout: Int32 = -1

    public init(application: String = "", icon: String = "", summary: String, body: String = "",
                actions: [String] = [], urgency: Urgency = .normal, timeout: Int32 = -1) {
        self.application = application
        self.icon = icon
        self.summary = Self.plainText(summary).replacingNewlines()
        self.body = Self.plainText(body)
        self.urgency = urgency
        self.timeout = timeout
        // Pairs: key, label.
        for index in stride(from: 0, to: actions.count - 1, by: 2) {
            if actions[index] == "default" {
                hasDefaultAction = true
            } else if !actions[index + 1].isEmpty {
                self.actions.append(Action(key: actions[index], label: actions[index + 1]))
            }
        }
    }

    /// Seconds on the screen; nil keeps it until it is closed.
    public var lifetime: Double? {
        if timeout > 0 { return max(1, Double(timeout) / 1000) }
        if timeout == 0 || urgency == .critical { return nil }
        return urgency == .low ? 4 : 7
    }

    /// `text` without tags (<b>, <a href="...">, <img .../>) and with its
    /// entities read. A < that starts no tag stays.
    public static func plainText(_ text: String) -> String {
        guard text.utf8.contains(where: { $0 == UInt8(ascii: "<") || $0 == UInt8(ascii: "&") }) else { return text }
        var result = "", rest = text[...]
        while let first = rest.first {
            if first == "<", let next = rest.dropFirst().first, next.isLetter || next == "/",
               let end = rest.firstIndex(of: ">") {
                if rest.dropFirst().prefix(2).lowercased() == "br" { result.append("\n") }
                rest = rest[rest.index(after: end)...]
            } else if first == "&", let end = rest.prefix(10).firstIndex(of: ";"),
                      let character = entity(rest[rest.index(after: rest.startIndex)..<end]) {
                result.append(character)
                rest = rest[rest.index(after: end)...]
            } else {
                result.append(first)
                rest = rest.dropFirst()
            }
        }
        return result
    }

    private static func entity(_ name: Substring) -> Character? {
        switch name {
        case "lt": return "<"
        case "gt": return ">"
        case "amp": return "&"
        case "quot": return "\""
        case "apos": return "'"
        case "nbsp": return "\u{A0}"
        default:
            guard name.first == "#" else { return nil }
            let digits = name.dropFirst()
            let code = digits.first == "x" || digits.first == "X" ? UInt32(digits.dropFirst(), radix: 16) : UInt32(digits)
            return code.flatMap(Unicode.Scalar.init).map(Character.init)
        }
    }
}

private extension String {
    func replacingNewlines() -> String { String(map { $0.isNewline ? " " : $0 }) }
}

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
