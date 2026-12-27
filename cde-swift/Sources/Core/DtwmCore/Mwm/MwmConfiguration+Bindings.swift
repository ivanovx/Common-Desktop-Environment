import Foundation

extension MwmConfiguration {
    /// Splits "mods<Event>detail contexts function" into the chord, contexts and function index.
    private static func splitBinding(
        _ line: Line,
        diagnostics: inout [String]
    ) -> (tokens: [Token], chord: String, contexts: MwmContext, function: Int?)? {
        guard !hasUnterminatedQuote(line.text) else {
            diagnostics.append(diagnostic(line, "unterminated quoted string in binding"))
            return nil
        }
        let tokens = tokenize(line.text)
        guard let chordIndex = tokens.firstIndex(where: { $0.text.contains("<") }) else {
            diagnostics.append(diagnostic(line, "malformed binding"))
            return nil
        }
        let functionIndex = tokens.indices.first(where: { $0 > chordIndex && isFunctionToken(tokens[$0]) })
        let chord = tokens[...chordIndex].map(\.text).joined(separator: " ")
        let contextEnd = functionIndex ?? tokens.endIndex
        guard contextEnd > chordIndex + 1 else {
            diagnostics.append(diagnostic(line, "binding is missing a context"))
            return nil
        }
        let contextText = tokens[(chordIndex + 1)..<contextEnd].map(\.text).joined()
        guard let contexts = parseContexts(contextText) else {
            diagnostics.append(diagnostic(line, "unknown or invalid context '\(contextText)'"))
            return nil
        }
        if functionIndex == nil {
            diagnostics.append(diagnostic(line, "binding has no function; using f.nop"))
        }
        return (tokens, chord, contexts, functionIndex)
    }

    static func parseKeyBinding(_ line: Line, diagnostics: inout [String]) -> MwmKeyBinding? {
        guard let parts = splitBinding(line, diagnostics: &diagnostics) else { return nil }
        guard let key = parseKeyChord(parts.chord) else {
            diagnostics.append(diagnostic(line, "invalid key specification '\(parts.chord)'"))
            return nil
        }
        let action: MwmAction
        if let function = parts.function {
            guard let parsed = parsedFunction(parts.tokens, at: function, in: line, diagnostics: &diagnostics) else {
                return nil
            }
            action = parsed
        } else { action = .nop }
        if case .separator = action {
            diagnostics.append(diagnostic(line, "f.separator is only valid in a menu; skipping binding"))
            return nil
        }
        if case .title = action {
            diagnostics.append(diagnostic(line, "f.title is only valid in a menu; skipping binding"))
            return nil
        }
        return MwmKeyBinding(
            key: key.name,
            modifiers: key.modifiers,
            contexts: parts.contexts,
            action: action
        )
    }

    static func parseButtonBinding(
        _ line: Line,
        diagnostics: inout [String]
    ) -> MwmButtonBinding? {
        guard let parts = splitBinding(line, diagnostics: &diagnostics) else { return nil }
        guard let chord = parseButtonChord(parts.chord) else {
            diagnostics.append(diagnostic(line, "invalid button specification '\(parts.chord)'"))
            return nil
        }
        let action: MwmAction
        if let function = parts.function {
            guard let parsed = parsedFunction(parts.tokens, at: function, in: line, diagnostics: &diagnostics) else {
                return nil
            }
            action = parsed
        } else { action = .nop }
        if case .separator = action {
            diagnostics.append(diagnostic(line, "f.separator is only valid in a menu; skipping binding"))
            return nil
        }
        if case .title = action {
            diagnostics.append(diagnostic(line, "f.title is only valid in a menu; skipping binding"))
            return nil
        }
        if case .postRootMenu = action {
            diagnostics.append(diagnostic(line, "f.post_rmenu is key-only; skipping button binding"))
            return nil
        }
        return MwmButtonBinding(
            button: chord.button,
            modifiers: chord.modifiers,
            contexts: parts.contexts,
            kind: chord.kind,
            action: action
        )
    }

    private static func parseContexts(_ text: String) -> MwmContext? {
        var result: MwmContext = []
        let frameParts: MwmContext = [.frame, .title, .system, .minimize, .maximize, .resize]
        let names = text.lowercased().split(separator: "|", omittingEmptySubsequences: false)
        guard !names.isEmpty, names.allSatisfy({ !$0.isEmpty }) else { return nil }
        for name in names {
            switch name {
            case "root": result.insert(.root)
            case "icon": result.insert(.icon)
            case "window": result.formUnion(frameParts.union([.window, .client]))
            // Legacy ParseContext maps `frame` to only the frame subcontext;
            // `window` is the union of frame/title/border/app subcontexts.
            case "frame": result.insert(.frame)
            case "title": result.insert(.title)
            case "app": result.insert(.client)
            case "border": result.insert(.resize)
            case "ifkey": result.insert(.ifkey)
            default: return nil
            }
        }
        return result.isEmpty ? nil : result
    }

    private static let modifierMasks: [String: UInt32] = [
        "none": 0, "shift": 1, "lock": 1 << 1, "ctrl": 1 << 2,
        "alt": 1 << 3, "meta": 1 << 3, "mod1": 1 << 3, "mod2": 1 << 4,
        "mod3": 1 << 5, "mod4": 1 << 6, "mod5": 1 << 7,
    ]

    private static func parseModifiers(_ text: String) -> UInt32? {
        var modifiers: UInt32 = 0
        for token in text.lowercased().split(whereSeparator: { $0.isWhitespace }) {
            let negated = token.hasPrefix("~")
            let name = String(negated ? token.dropFirst() : token[...])
            guard let mask = modifierMasks[name] else { return nil }
            if negated { modifiers &= ~mask } else { modifiers |= mask }
        }
        return modifiers
    }

    public static func parseKeyChord(_ text: String) -> (name: String, modifiers: UInt32)? {
        guard let open = text.firstIndex(of: "<"), let close = text[ text.index(after: open)... ].firstIndex(of: ">"),
              String(text[text.index(after: open)..<close]).lowercased() == "key",
              let modifiers = parseModifiers(String(text[..<open])) else { return nil }
        let detail = text[text.index(after: close)...]
        guard !detail.isEmpty else { return nil }
        let name = String(detail).trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, !name.contains(where: { $0.isWhitespace }) else { return nil }
        return (name, modifiers)
    }

    private static func parseButtonChord(
        _ text: String
    ) -> (button: Int, modifiers: UInt32, kind: MwmButtonEvent)? {
        guard let open = text.firstIndex(of: "<"), let close = text.firstIndex(of: ">"),
              open < close,
              text[text.index(after: close)...].allSatisfy({ $0.isWhitespace }),
              let modifiers = parseModifiers(String(text[..<open])) else { return nil }
        let event = text[text.index(after: open)..<close].lowercased()
        guard event.hasPrefix("btn"), let button = Int(String(event.dropFirst(3).prefix(1))),
              (1...5).contains(button) else { return nil }
        let kind: MwmButtonEvent
        switch event.dropFirst(4) {
        case "down": kind = .press
        case "up": kind = .release
        case "click": kind = .click
        case "click2": kind = .doubleClick
        default: return nil
        }
        return (button, modifiers, kind)
    }
}
