import DtFileCore
import DtPanelCore
import Foundation
import MotifControls
import MotifGraphics
import MotifX11

extension TextEditor {
    enum Outcome { case editing, commit, cancel }

    /// Applies a key to the field. Pasted text comes later, to `paste`.
    mutating func handle(_ key: KeyStroke, _ clipboard: FormClipboard, paste: @escaping (String) -> Void) -> Outcome {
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
        case 0x63 where key.control: clipboard.copy(selectedText, time: key.time)
        case 0x78 where key.control:
            clipboard.copy(selectedText, time: key.time)
            insert("")
        case 0x76 where key.control, XKey.insert where key.shift: clipboard.paste(time: key.time, receive: paste)
        case XKey.insert where key.control: clipboard.copy(selectedText, time: key.time)
        default: if let text = key.text { insert(text) }
        }
        return .editing
    }
}
