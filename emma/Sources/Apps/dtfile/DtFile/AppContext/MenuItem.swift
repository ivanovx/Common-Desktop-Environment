import CX11
import MotifControls

/// One row of a pull-down or context menu together with what it does.
struct MenuItem {
    var label: String
    var icon: String?
    var shortcut: String?
    var isEnabled = true
    var isChecked = false
    var children: [MenuItem]?
    var isSeparator = false
    var action: () -> Void = {}

    init(_ label: String, icon: String? = nil, shortcut: String? = nil, enabled: Bool = true,
         checked: Bool = false, action: @escaping () -> Void) {
        self.label = label
        self.icon = icon
        self.shortcut = shortcut
        isEnabled = enabled
        isChecked = checked
        self.action = action
    }

    init(_ label: String, icon: String? = nil, children: [MenuItem]) {
        self.label = label
        self.icon = icon
        self.children = children
        isEnabled = !children.isEmpty
    }

    static var separator: MenuItem {
        var item = MenuItem("", action: {})
        item.isSeparator = true
        return item
    }
}
