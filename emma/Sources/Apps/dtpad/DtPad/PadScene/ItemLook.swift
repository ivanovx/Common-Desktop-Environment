/// A row of the open menu.
struct ItemLook: Hashable {
    var label: String
    var shortcut: String
    var hasSeparator: Bool
    var isEnabled: Bool
    var isHovered: Bool
    var isChecked: Bool
}
