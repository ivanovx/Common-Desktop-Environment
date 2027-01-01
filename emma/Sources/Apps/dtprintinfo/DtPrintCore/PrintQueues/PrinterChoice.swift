import Foundation

/// Which printers the window shows (DtApp.C).
public enum PrinterChoice: Equatable {
    case all
    case one(String)

    /// `-p name`, else LPDEST or PRINTER, else the default of the system.
    public static func choose(arguments: [String], environment: [String: String], systemDefault: String?) -> PrinterChoice? {
        if arguments.contains("-all") { return .all }
        if let index = arguments.firstIndex(of: "-p"), index + 1 < arguments.count { return .one(arguments[index + 1]) }
        for name in ["LPDEST", "PRINTER"] {
            if let value = environment[name], !value.isEmpty { return .one(value) }
        }
        return systemDefault.map { .one($0) }
    }
}
