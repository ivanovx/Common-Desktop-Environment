import EDSText
import Foundation

/// "Set Options" (DtSetPref.C), kept in the session (`DtApp::SaveYourSelf`).
public struct PrintSettings: Equatable, Sendable {
    public enum Representation: String, CaseIterable, Sendable {
        case largeIcon = "LargeIcon", smallIcon = "SmallIcon", nameOnly = "NameOnly", details = "Details"

        public var label: String {
            switch self {
            case .largeIcon: "Large Icon"
            case .smallIcon: "Small Icon"
            case .nameOnly: "Name Only"
            case .details: "Details"
            }
        }
    }

    public var representation = Representation.largeIcon
    public var showsLabels = true
    public var onlyMine = false
    /// Seconds between two looks at the queues.
    public var interval = 30
    public var showsProblemFlag = true
    public var showsStatusLine = true
    /// Print Manager: printers that are hidden and printers that are open.
    public var hidden: Set<String> = []
    public var open: Set<String> = []

    public static let intervals = 1...300

    public init() {}

    /// The resources of a session file.
    public var sessionText: String {
        var lines = [
            "ShowOnlyMine: \(onlyMine ? 1 : 0)", "ShowMessageLine: \(showsStatusLine ? 1 : 0)",
            "ShowDetailsLabel: \(showsLabels ? 1 : 0)", "ShowProblemFlag: \(showsProblemFlag ? 1 : 0)",
            "UpdateInterval: \(interval)", "Representation: \(representation.rawValue)",
        ]
        for name in hidden.union(open).sorted() {
            lines.append("\(name).Visible: \(hidden.contains(name) ? 0 : 1)")
            lines.append("\(name).Open: \(open.contains(name) ? 1 : 0)")
        }
        return lines.map { "*" + $0 }.joined(separator: "\n") + "\n"
    }

    /// Settings from resources: `value` gives the value of a name.
    public init(resource value: (String) -> String?, printers: [String] = []) {
        func flag(_ name: String) -> Bool? { value(name).map { $0 == "1" || $0.lowercased() == "true" } }
        onlyMine = flag("ShowOnlyMine") ?? onlyMine
        showsStatusLine = flag("ShowMessageLine") ?? showsStatusLine
        showsLabels = flag("ShowDetailsLabel") ?? showsLabels
        showsProblemFlag = flag("ShowProblemFlag") ?? showsProblemFlag
        if let text = value("UpdateInterval"), let seconds = Int(text) { interval = min(max(seconds, Self.intervals.lowerBound), Self.intervals.upperBound) }
        if let text = value("Representation"), let kind = Representation(rawValue: text) { representation = kind }
        for name in printers {
            if flag(name + ".Visible") == false { hidden.insert(name) }
            if flag(name + ".Open") == true { open.insert(name) }
        }
    }
}
