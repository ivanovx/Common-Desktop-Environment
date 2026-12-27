import CX11

/// An item of a menu of a form.
public struct FormMenuItem {
    public let label: String
    /// "Ctrl+C". In a menu bar the form runs the item for that key.
    public let shortcut: String?
    public let isEnabled: Bool
    public let isChecked: Bool
    public let children: [FormMenuItem]
    public let isSeparator: Bool
    public let action: () -> Void

    public init(_ label: String, shortcut: String? = nil, isEnabled: Bool = true, isChecked: Bool = false, action: @escaping () -> Void) {
        (self.label, self.shortcut, self.isEnabled, self.isChecked, self.action) = (label, shortcut, isEnabled, isChecked, action)
        (children, isSeparator) = ([], false)
    }

    public init(_ label: String, isEnabled: Bool = true, children: [FormMenuItem]) {
        (self.label, self.isEnabled, self.children) = (label, isEnabled, children)
        (shortcut, isChecked, isSeparator, action) = (nil, false, false, {})
    }

    private init() {
        (label, shortcut, isEnabled, isChecked, children, isSeparator, action) = ("", nil, false, false, [], true, {})
    }

    public static var separator: FormMenuItem { FormMenuItem() }

    /// The item with this key, also in the submenus.
    public static func find(_ shortcut: String, in items: [FormMenuItem]) -> FormMenuItem? {
        for item in items where item.isEnabled {
            if item.shortcut == shortcut { return item }
            if let found = find(shortcut, in: item.children) { return found }
        }
        return nil
    }
}
