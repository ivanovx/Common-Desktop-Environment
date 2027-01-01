import Foundation

public struct SaverChoice: Equatable, Sendable {
    public var action: String, title: String
    public init(action: String, title: String) { (self.action, self.title) = (action, title) }

    /// The savers of DTSCREENSAVERLIST, or else of the database, by title.
    public static func list(variable: String?, actions: [String], title: (String) -> String?) -> [SaverChoice] {
        let listed = (variable ?? "").split(whereSeparator: \.isWhitespace).map(String.init)
        let names = listed.isEmpty ? actions.filter { $0.hasPrefix("StartDtscreen") } : listed
        var seen = Set<String>()
        // One without an action cannot run.
        return names.filter { seen.insert($0).inserted }.compactMap { name in title(name).map { SaverChoice(action: name, title: $0) } }
            .sorted { $0.title < $1.title }
    }

    /// Rows for the savers of the session. One is always on: the blank
    /// screen if none of them is here.
    public static func rows(of selected: [String], in list: [SaverChoice]) -> Set<Int> {
        let rows = Set(list.indices.filter { selected.contains(list[$0].action) })
        guard rows.isEmpty, !list.isEmpty else { return rows }
        return [list.firstIndex { $0.action == "StartDtscreenBlank" } ?? list.count - 1]
    }
}
