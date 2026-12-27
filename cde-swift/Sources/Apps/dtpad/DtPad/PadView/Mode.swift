import Foundation
import MotifGraphics

enum Mode {
    case edit
    case input(label: String, text: [Character], cursor: Int, onEnter: (String) -> Void)
    case confirm(label: String, keys: String, handler: (Character) -> Void)
}
