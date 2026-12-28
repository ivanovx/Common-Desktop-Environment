import DtPanelCore
import Foundation

/// Owns CDE Front Panel control policy and action resolution, independent of X11 drawing.
final class FrontPanelController {
    private(set) lazy var configuration = try? loader.loadConfiguration()
    /// Many files, needed for the first click and not to show the panel.
    private lazy var actions = ActionRegistry(loader: loader)
    let loader: FpLoader
    private var lastActivation: (identity: String, time: Date)?

    init(loader: FpLoader = FpLoader()) {
        self.loader = loader
    }

    func label(for action: PanelAction) -> String? {
        actions.label(for: action)
    }

    /// Resolves the historical `f.action name [arguments...]` form through the
    /// same `.dt` action database used by Front Panel controls.
    func command(forDesktopAction specification: String) -> String? {
        let words = Self.shellWords(specification)
        guard let name = words.first else { return nil }
        return actions.shellCommand(for: PanelAction(name: name, arguments: Array(words.dropFirst())))
    }

    /// Returns an executable shell command when the configured click policy is met.
    /// The default CDE policy is double click; a rejected first click leaves state intact.
    func pushCommand(for control: ControlSpec, identity: String, at time: Date = Date()) -> String? {
        guard let action = control.pushAction else { return nil }
        guard acceptsActivation(identity: identity, at: time) else { return nil }
        return actions.shellCommand(for: action)
    }

    /// Resolves `DROP_ACTION` using dropped paths as trailing action arguments.
    func dropCommand(for control: ControlSpec, files: [String]) -> String? {
        guard let action = control.dropAction, !files.isEmpty else { return nil }
        return actions.shellCommand(for: action, extraFiles: files)
    }

    private func acceptsActivation(identity: String, at time: Date) -> Bool {
        guard (configuration?.panel.controlBehavior ?? .doubleClick) != .singleClick else {
            lastActivation = nil
            return true
        }
        if let lastActivation,
           lastActivation.identity == identity,
           time.timeIntervalSince(lastActivation.time) >= 0,
           time.timeIntervalSince(lastActivation.time) <= 0.5 {
            self.lastActivation = nil
            return true
        }
        lastActivation = (identity, time)
        return false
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
