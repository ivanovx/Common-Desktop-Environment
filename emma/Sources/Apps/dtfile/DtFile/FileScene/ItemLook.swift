import DtFileCore
import MotifControls

/// An entry in the file pane.
struct ItemLook: Hashable {
    var name: String
    var view: ViewMode
    var icon: String
    /// The icon arrives later, from a worker thread.
    var hasIcon: Bool
    var isLink: Bool
    var isSelected: Bool
    /// Cut to the clipboard.
    var isFaded: Bool
    var isDropTarget: Bool
    /// The name is under the field in which it is edited.
    var isRenamed: Bool
    /// Only for the view that shows more than the name.
    var details: FileEntry?
}
