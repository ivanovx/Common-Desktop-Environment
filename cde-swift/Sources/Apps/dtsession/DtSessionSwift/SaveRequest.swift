import Dispatch
import Foundation
import CDEBus
import enum DtSvcCore.ShortCommand

/// The arguments of Save_Session (vtype names as in C).
struct SaveRequest: Equatable {
    /// SmSaveGlobal 0, SmSaveLocal 1, SmSaveBoth 2.
    var saveType: Int32
    var shutdown = false
    /// SmInteractStyleNone 0, Errors 1, Any 2.
    var interactStyle: Int32 = 2
    var fast = false
    var global = true
    var numSessionsBackedup: Int?

    /// nil when save_type is missing or unknown; C posts an error dialog.
    init?(arguments: [(type: String, value: String)]) {
        var type: Int32?
        for (name, value) in arguments {
            switch name {
            case "save_type":
                switch value {
                case "Local": type = 1
                case "Global": type = 0
                case "Both": type = 2
                default: return nil
                }
            case "shutdown": shutdown = value == "True" ? true : value == "False" ? false : shutdown
            case "interact_style":
                if value == "None" { interactStyle = 0 } else if value == "Errors" { interactStyle = 1 }
            case "fast": fast = value == "True" ? true : value == "False" ? false : fast
            case "global": global = value == "True" ? true : value == "False" ? false : global
            case "num_sessions_backedup":
                if let count = Int(value), count > 0 { numSessionsBackedup = count }
            default:
                fputs("dtsession-swift: Save_Session has the unknown argument '\(name)'\n", stderr)
            }
        }
        guard let type else { return nil }
        saveType = type
    }
}
