import DtPanelCore
import Foundation

/// The actions of the desktop that a menu or a key of the window manager runs.
final class DesktopActionController {
    /// Many files, needed for the first action and not at the start.
    private lazy var actions = ActionRegistry(loader: loader)
    let loader: FpLoader

    init(loader: FpLoader = FpLoader()) {
        self.loader = loader
    }

    /// Resolves the historical `f.action name [arguments...]` form through the
    /// `.dt` action database.
    func command(forDesktopAction specification: String) -> String? {
        let words = Self.shellWords(specification)
        guard let name = words.first else { return nil }
        return actions.shellCommand(for: PanelAction(name: name, arguments: Array(words.dropFirst())))
    }

    private static func shellWords(_ text: String) -> [String] {
        var words: [String] = []
        var word = ""
        var quote: Character?
        var escaped = false
        var started = false
        for character in text {
            if escaped {
                word.append(character)
                escaped = false
                started = true
            } else if character == "\\" && quote != "'" {
                escaped = true
                started = true
            } else if let activeQuote = quote {
                if character == activeQuote { quote = nil }
                else { word.append(character) }
                started = true
            } else if character == "'" || character == "\"" {
                quote = character
                started = true
            } else if character.isWhitespace {
                if started { words.append(word); word = ""; started = false }
            } else {
                word.append(character)
                started = true
            }
        }
        if escaped { word.append("\\") }
        if started { words.append(word) }
        return words
    }
}
