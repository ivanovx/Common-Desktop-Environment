// The operations the desktop programs send one another on the bus. Each
// is a request (one program handles it) or a notice (everyone may watch).

import Foundation

public enum DesktopOperation {
    /// Request: open the Control Panel, at the page named by the file
    /// argument ("" for the first one). dtcontrol handles it.
    public static let controlPanel = "Control_Panel"
    /// Request: show the Task Manager. dttaskman handles it.
    public static let taskManager = "Task_Manager"
    /// Notice: the settings of the panel applets (~/.dt/panel-applets)
    /// changed. Argument "sender": the process id of the program that
    /// changed them, so it can ignore its own notice.
    public static let panelAppletsChanged = "Panel_Applets_Changed"

    /// The "sender" argument of a notice from this process.
    public static var senderArgument: BusArgument {
        BusArgument(type: "sender", text: String(getpid()))
    }

    /// True when the notice came from this process.
    public static func isOwn(_ arguments: [BusArgument]) -> Bool {
        arguments.first { $0.type == "sender" }?.text == String(getpid())
    }
}

