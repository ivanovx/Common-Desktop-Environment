import DtFileCore
import DtPanelCore
import Foundation
import MotifControls
import MotifGraphics
import MotifX11

extension TextEditor {
    enum Outcome { case editing, commit, cancel }

    /// Applies a key to the field.
    mutating func handle(_ key: KeyStroke) -> Outcome {
        switch key.symbol {
        case XKey.enter: return .commit
        case XKey.escape: return .cancel
        case XKey.backSpace: backspace()
        case XKey.delete: deleteForward()
        case XKey.left: left(extending: key.shift)
        case XKey.right: right(extending: key.shift)
        case XKey.home: home(extending: key.shift)
        case XKey.end: end(extending: key.shift)
        case 0x61 where key.control: selectAll()
        default: if let text = key.text { insert(text) }
        }
        return .editing
    }
}
