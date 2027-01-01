import EDSVersion
import EDSText
import Foundation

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
        return """
            ################################################################

            #   Actions and Datatypes for Printer "\(queue)"

            #   \(EDSVersion.title)

            #   This file was created by the "dtprintinfo" program.

            #   Date of creation: \(TimeText.string(created.timeIntervalSince1970, "%a %b %-d %H:%M:%S %Y"))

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
