import DtFileCore
import Foundation

/// How one part of the file window looks: everything that its painting
/// depends on. See `PaintedScene`.
enum FileLook: Hashable {
    case background
    case item(ItemLook)
    case band
    case renameField(TextEditor)
    case tree
    case treeRow(label: String, depth: Int, current: Bool, expanded: Bool)
    case treeEdge
    case scrollTrack
    case scrollThumb
    case menuBar
    case menuButton(label: String, open: Bool)
    case toolbar
    case toolButton(id: String, label: String, active: Bool)
    case pathBar
    case location(String)
    case locationField(TextEditor)
    case statusBar
    case statusText(String)
    case showAll(Bool)
}
