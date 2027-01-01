import Foundation

extension MwmConfiguration {
    // MARK: - Parsing

    struct Token {
        let text: String
        let quoted: Bool
        let start: String.Index
    }

    struct Line {
        let source: String
        let number: Int
        let text: String
    }

    struct PhysicalLine {
        let source: String
        let number: Int
        let text: String
    }

    static func diagnostic(_ line: Line, _ message: String) -> String {
        "\(line.source):\(line.number): \(message)"
    }

    static func hasUnterminatedQuote(_ text: String) -> Bool {
        var quoted = false
        var escaped = false
        for character in text {
            if escaped {
                escaped = false
            } else if character == "\\" {
                escaped = true
            } else if character == "\"" {
                quoted.toggle()
            }
        }
        return quoted
    }

    public static func parse(
        _ text: String,
        baseDirectory: URL? = nil,
        sourceURL: URL? = nil,
        deferReferenceValidation: Bool = false
    ) throws -> MwmConfiguration {
        let source = sourceURL?.standardizedFileURL.path ?? "<string>"
        let initialStack = sourceURL.map { Set([$0.standardizedFileURL]) } ?? []
        let physicalLines = text.components(separatedBy: .newlines).enumerated().map {
            PhysicalLine(source: source, number: $0.offset + 1, text: $0.element)
        }
        let expanded = expandIncludes(
            physicalLines,
            baseDirectory: baseDirectory,
            includeStack: initialStack,
            depth: 0
        )
        let lines = logicalLines(expanded.lines)
        var menus: [String: MwmMenu] = [:]
        var keySets: [String: [MwmKeyBinding]] = [:]
        var buttonSets: [String: [MwmButtonBinding]] = [:]
        var diagnostics = expanded.diagnostics

        var index = 0
        while index < lines.count {
            let header = lines[index]
            index += 1
            var headerTokens = tokenize(header.text)
            guard let keyword = headerTokens.first?.text.lowercased() else { continue }
            var opened = false
            if headerTokens.last?.text == "{", !headerTokens.last!.quoted {
                opened = true
                headerTokens.removeLast()
            }
            if !opened, index < lines.count, lines[index].text == "{" {
                opened = true
                index += 1
            }
            guard opened else {
                diagnostics.append(diagnostic(header, "expected '{' after \(keyword)"))
                continue
            }
            var body: [Line] = []
            var depth = 1
            var closed = false
            while index < lines.count {
                let line = lines[index]
                index += 1
                if line.text == "}" {
                    depth -= 1
                    if depth == 0 {
                        closed = true
                        break
                    }
                } else if line.text.hasSuffix("{") {
                    depth += 1
                }
                body.append(line)
            }
            guard closed else {
                diagnostics.append(diagnostic(header, "unterminated \(keyword) block"))
                break
            }
            let name = headerTokens.count >= 2 ? headerTokens[1].text : ""
            if ["menu", "keys", "buttons"].contains(keyword), name.isEmpty {
                diagnostics.append(diagnostic(header, "\(keyword) block has no name; skipping contents"))
            }
            switch keyword {
            case "menu" where !name.isEmpty:
                menus[name] = MwmMenu(
                    name: name,
                    items: body.compactMap { parseMenuItem($0, diagnostics: &diagnostics) }
                )
            case "keys" where !name.isEmpty:
                keySets[name] = body.compactMap { parseKeyBinding($0, diagnostics: &diagnostics) }
            case "buttons" where !name.isEmpty:
                buttonSets[name] = body.compactMap { parseButtonBinding($0, diagnostics: &diagnostics) }
            default:
                // EDS blocks (Controls, Set, ...) are handled by the dtwm layer.
                break
            }
        }
        if !deferReferenceValidation {
            validateMenuReferences(menus: &menus, diagnostics: &diagnostics)
        }
        return MwmConfiguration(
            menus: menus,
            keyBindings: keySets[defaultKeyBindingsName] ?? [],
            buttonBindings: buttonSets[defaultButtonBindingsName] ?? [],
            keyBindingSets: keySets,
            buttonBindingSets: buttonSets,
            diagnostics: diagnostics
        )
    }

    static func isFunctionToken(_ token: Token) -> Bool {
        guard !token.quoted else { return false }
        return token.text.lowercased().hasPrefix("f.") || token.text.hasPrefix("!")
    }

    static func parseFunction(
        _ tokens: [Token],
        at index: Int,
        in line: String
    ) -> MwmAction {
        var name = tokens[index].text.lowercased()
        let rest = Array(tokens[(index + 1)...])
        var argumentStart: String.Index?
        var inline: String?
        if name.hasPrefix("!") {
            let raw = String(line[tokens[index].start...])
            inline = String(raw.dropFirst()).trimmingCharacters(in: .whitespaces)
            name = "f.exec"
            argumentStart = nil
        } else {
            argumentStart = rest.first?.start
        }
        var argument: String?
        if name == "f.action" {
            if let start = argumentStart {
                argument = String(line[start...]).trimmingCharacters(in: .whitespaces)
            }
        } else if name == "f.exec" {
            if let inline, !inline.isEmpty {
                argument = inline
            } else if rest.count == 1, rest[0].quoted {
                argument = rest[0].text
            } else if let start = argumentStart {
                argument = String(line[start...]).trimmingCharacters(in: .whitespaces)
            }
        } else if ["f.lower", "f.raise", "f.normalize_and_raise"].contains(name),
                  let start = argumentStart {
            argument = String(line[start...]).trimmingCharacters(in: .whitespaces)
        } else if ["f.cci", "f.next_key", "f.prev_key"].contains(name), !rest.isEmpty {
            argument = rest.map(\.text).joined(separator: " ")
        } else if let first = rest.first {
            // Legacy ParseWmFuncStrArg/GetString consumes one quoted or bare
            // argument. Preserve spaces within one quoted token only.
            argument = first.text
        }
        return action(name: name, argument: argument)
    }

    private static func parseMenuItem(_ line: Line, diagnostics: inout [String]) -> MwmMenuItem? {
        guard !hasUnterminatedQuote(line.text) else {
            diagnostics.append(diagnostic(line, "unterminated quoted string in menu item"))
            return nil
        }
        let tokens = tokenize(line.text)
        if let first = tokens.first, !first.quoted,
           ["<", "->", "=", "~"].contains(where: { first.text.hasPrefix($0) }) {
            var specification = line.text.trimmingCharacters(in: .whitespaces)
            let modifier: String
            if specification.hasPrefix("=>") {
                modifier = "delimit_cascade"
                specification.removeFirst(2)
            } else if specification.hasPrefix("->") {
                modifier = "cascade"
                specification.removeFirst(2)
            } else if specification.hasPrefix("=") {
                modifier = "delimit"
                specification.removeFirst()
            } else if specification.hasPrefix("~") {
                modifier = "exclude"
                specification.removeFirst()
            } else {
                modifier = "none"
            }
            guard let action = parseCCI("\(modifier) \(specification)") else {
                diagnostics.append(diagnostic(line, "invalid client command specification"))
                return nil
            }
            return MwmMenuItem(
                label: "DEFAULT_NAME", mnemonic: nil, accelerator: nil, action: action,
                sourceLocation: "\(line.source):\(line.number)"
            )
        }
        guard let functionIndex = tokens.firstIndex(where: isFunctionToken) else {
            diagnostics.append(diagnostic(line, "menu item has no function; using f.nop"))
            let label = tokens.first.map { $0.text == "no-label" && !$0.quoted ? "" : $0.text } ?? ""
            return MwmMenuItem(
                label: label, mnemonic: nil, accelerator: nil, action: .nop,
                sourceLocation: "\(line.source):\(line.number)"
            )
        }
        var label = ""
        var mnemonic: String?
        var acceleratorParts: [String] = []
        for (offset, token) in tokens[..<functionIndex].enumerated() {
            if offset == 0 {
                label = token.text == "no-label" && !token.quoted ? "" : token.text
            } else if !token.quoted, token.text.hasPrefix("_") {
                let candidate = String(token.text.dropFirst())
                if candidate.count == 1, label.contains(candidate) {
                    mnemonic = candidate
                } else {
                    diagnostics.append(diagnostic(line, "invalid mnemonic specification '\(token.text)' for label '\(label)'"))
                }
            } else {
                acceleratorParts.append(token.text)
            }
        }
        let accelerator = acceleratorParts.joined(separator: " ")
        let parsedAccelerator = accelerator.isEmpty ? nil : parseKeyChord(accelerator)
        if !accelerator.isEmpty, parsedAccelerator == nil {
            diagnostics.append(diagnostic(line, "invalid menu accelerator '\(accelerator)'"))
            return nil
        }
        guard let action = parsedFunction(tokens, at: functionIndex, in: line, diagnostics: &diagnostics) else {
            return nil
        }
        if case .postRootMenu = action {
            diagnostics.append(diagnostic(line, "f.post_rmenu is key-only; skipping menu item"))
            return nil
        }
        if case .postWindowMenu = action {
            diagnostics.append(diagnostic(line, "f.post_wmenu is key/button-only; skipping menu item"))
            return nil
        }
        return MwmMenuItem(
            label: label,
            mnemonic: mnemonic,
            accelerator: parsedAccelerator == nil ? nil : accelerator,
            action: action,
            sourceLocation: "\(line.source):\(line.number)"
        )
    }

    static func validateMenuReferences(
        menus: inout [String: MwmMenu],
        diagnostics: inout [String]
    ) {
        func reaches(_ start: String, _ target: String, visited: inout Set<String>) -> Bool {
            guard visited.insert(start).inserted, let menu = menus[start] else { return false }
            for item in menu.items {
                guard case .menu(let next) = item.action else { continue }
                if next == target || reaches(next, target, visited: &visited) { return true }
            }
            return false
        }

        for menuName in menus.keys.sorted() {
            guard let menu = menus[menuName] else { continue }
            var items = menu.items
            for index in items.indices {
                guard case .menu(let target) = items[index].action else { continue }
                let location = items[index].sourceLocation ?? "<configuration>"
                if menus[target] == nil {
                    diagnostics.append("\(location): menu '\(menuName)' references missing cascade menu '\(target)'")
                    items[index] = MwmMenuItem(
                        label: items[index].label, mnemonic: items[index].mnemonic,
                        accelerator: items[index].accelerator, action: .nop,
                        sourceLocation: items[index].sourceLocation
                    )
                    continue
                }
                var visited: Set<String> = []
                if target == menuName || reaches(target, menuName, visited: &visited) {
                    diagnostics.append("\(location): cyclic cascade '\(menuName)' -> '\(target)'")
                    items[index] = MwmMenuItem(
                        label: items[index].label, mnemonic: items[index].mnemonic,
                        accelerator: items[index].accelerator, action: .nop,
                        sourceLocation: items[index].sourceLocation
                    )
                }
            }
            menus[menuName] = MwmMenu(name: menuName, items: items)
        }
    }
}
