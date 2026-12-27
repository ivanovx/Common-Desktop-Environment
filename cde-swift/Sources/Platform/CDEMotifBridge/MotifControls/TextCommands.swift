import CX11
import MotifGraphics

/// Ctrl+A, C, X and V in both kinds of text.
enum TextCommands {
    static func run(_ command: Character, on model: inout TextModel, form: FormWindow?, isEditable: Bool = true,
                    paste: @escaping (String) -> Void) -> Bool {
        switch command {
        case "a": model.selectAll()
        case "c": form?.context.clipboard.copy(model.selectedText)
        case "x" where isEditable:
            form?.context.clipboard.copy(model.selectedText)
            model.deleteSelection()
        case "v" where isEditable:
            form?.context.clipboard.paste(receive: paste)
        default: return false
        }
        return true
    }
}
