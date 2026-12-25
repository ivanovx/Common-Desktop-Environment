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

/// The desktop action of a printer, so that files can be dropped on it
/// (`DtPrinterIcon::CreateActionFile`, DtPrtProps.C).
public struct PrinterAction: Equatable, Sendable {
    public var queue: String
    public var label: String
    public var icon: String
    public var description: String

    public static let defaultIcon = "Fpprnt"

    public init(queue: String, label: String? = nil, icon: String = PrinterAction.defaultIcon, description: String? = nil) {
        self.queue = queue
        self.label = label ?? queue
        self.icon = icon
        self.description = description ?? "This is the \(queue) printer queue."
    }

    public func text(created: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEE MMM d HH:mm:ss yyyy"
        return """
            ################################################################

            #   Actions and Datatypes for Printer "\(queue)"

            #   Common Desktop Environment 1.0

            #   This file was created by the "dtprintinfo" program.

            #   Date of creation: \(formatter.string(from: created))

            ################################################################

            ACTION \(queue)_Print
            {
                    ARG_TYPE                *
                    LABEL                   \(label)
                    ICON                    \(icon)
                    TYPE                    COMMAND
                    WINDOW_TYPE             NO_STDIO
                    EXEC_STRING             env LPDEST=\(queue) \\
                                            dtaction Print %(File)Arg_1%
                    DESCRIPTION             \(description)
            }

            ACTION \(queue)_Print
            {
                    ARG_COUNT               0
                    TYPE                    COMMAND
                    WINDOW_TYPE             NO_STDIO
                    EXEC_STRING             dtaction Dtprintinfo \(queue)
            }

            """
    }

    /// The label, icon and description again from the file.
    public init?(queue: String, text: String) {
        var label: String?, icon: String?, description: String?
        for raw in text.split(separator: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            let key = line.prefix { !$0.isWhitespace }
            let value = line.dropFirst(key.count).trimmingCharacters(in: .whitespaces)
            switch key {
            case "LABEL" where label == nil: label = value
            case "ICON" where icon == nil: icon = value
            case "DESCRIPTION" where description == nil: description = value
            default: break
            }
        }
        guard label != nil || icon != nil else { return nil }
        self.init(queue: queue, label: label, icon: icon ?? Self.defaultIcon, description: description)
    }

    /// Where the file of the system is (-populate) and the one of the user.
    public static func systemPath(configuration: String, language: String?, queue: String) -> String {
        let language = (language?.isEmpty ?? true) ? "C" : language!
        return "\(configuration)/appconfig/types/\(language)/\(queue).dt"
    }

    public static func userPath(home: String, queue: String) -> String { "\(home)/.dt/types/\(queue).dt" }

    /// The empty executable file that stands for the printer when it is
    /// dragged to the File Manager or the Front Panel.
    public static func printerFile(home: String, queue: String) -> String { "\(home)/.dt/.Printers/\(queue)_Print" }
}
