import CDEGeometry
import CX11
import DtPanelCore
import MotifGraphics

/// Изскачащ подпанел (override-redirect прозорец над контрола).
struct Popup {
    var canvas: PixmapCanvas
    var node: SubpanelNode
    var cells: [PixelRect]
    var titleHeight: Int
    var owner: LayoutItem.Kind
    var hover: Int?
}
