/// One row of an applet's settings menu (right mouse button).
struct AppletMenuItem {
    var label: String
    var checked = false
    var enabled = true
    var children: [AppletMenuItem]?
    var action: (() -> Void)?
    var isSeparator = false

    init(_ label: String, checked: Bool = false, enabled: Bool = true, action: (() -> Void)? = nil) {
        self.label = label
        self.checked = checked
        self.enabled = enabled
        self.action = action
    }

    init(_ label: String, children: [AppletMenuItem]) {
        self.label = label
        self.children = children
    }

    /// A row that only tells something.
    static func info(_ label: String) -> AppletMenuItem { AppletMenuItem(label, enabled: false) }

    static let separator: AppletMenuItem = {
        var item = AppletMenuItem("")
        item.isSeparator = true
        return item
    }()
}
