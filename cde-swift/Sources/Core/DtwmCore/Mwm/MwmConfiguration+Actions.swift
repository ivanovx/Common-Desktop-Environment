import Foundation

extension MwmConfiguration {
    static func parsedFunction(
        _ tokens: [Token],
        at index: Int,
        in line: Line,
        diagnostics: inout [String]
    ) -> MwmAction? {
        let functionName = tokens[index].text.lowercased()
        let argumentExists = tokens.count > index + 1
        let requiresArgument: Set<String> = [
            "f.exec", "f.menu", "f.goto_workspace", "f.create_workspace", "f.delete_workspace",
            "f.change_workspace_title", "f.screen", "f.invoke_command", "f.action",
            "f.send_msg", "f.cci",
        ]
        if requiresArgument.contains(functionName), !argumentExists {
            diagnostics.append(diagnostic(line, "missing argument for '\(functionName)'; skipping record"))
            return nil
        }
        let parsed = parseFunction(tokens, at: index, in: line.text)
        if case .exec(let command) = parsed, command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            diagnostics.append(diagnostic(line, "empty shell command; skipping record"))
            return nil
        }
        if ["f.circle_down", "f.circle_up", "f.next_key", "f.prev_key"].contains(functionName) {
            let argument = tokens.dropFirst(index + 1).map(\.text).joined(separator: " ")
            if !argument.isEmpty, !isValidGroup(argument) {
                diagnostics.append(diagnostic(line, "invalid group argument for '\(functionName)'; skipping record"))
                return nil
            }
        }
        if case .unknown(let name, _) = parsed {
            if ["f.send_msg", "f.cci"].contains(name) {
                diagnostics.append(diagnostic(line, "invalid argument for '\(name)'; skipping record"))
                return nil
            }
            diagnostics.append(diagnostic(line, "unknown or invalid function '\(name)'; using f.nop"))
            return .nop
        }
        return parsed
    }

    public static func parseAction(_ tokens: [String]) -> MwmAction {
        guard let name = tokens.first?.lowercased() else { return .unknown("", nil) }
        let argument = tokens.count > 1 ? tokens.dropFirst().joined(separator: " ") : nil
        return action(name: name, argument: argument)
    }

    static func action(name: String, argument: String?) -> MwmAction {
        switch name {
        case "f.beep": return .beep
        case "f.circle_down": return .circleDown(parseGroup(argument))
        case "f.circle_up": return .circleUp(parseGroup(argument))
        case "f.cci": return parseCCI(argument) ?? .unknown(name, argument)
        case "f.exec": return .exec(argument ?? "")
        case "f.action": return .desktopAction(argument ?? "")
        case "f.help", "f.help_mode", "f.marquee_selection", "f.set_context", "f.zz_debug":
            return .unknown(name, argument)
        case "f.focus_color": return .focusColor
        case "f.focus_key": return .focusKey
        case "f.toggle_frontpanel": return .toggleFrontPanel
        case "f.rename": return .rename
        case "f.version": return .version
        case "f.workspace_presence": return .workspacePresence
        case "f.goto_workspace": return .goToWorkspace(argument ?? "")
        case "f.create_workspace": return .createWorkspace(argument ?? "")
        case "f.delete_workspace": return .deleteWorkspace(argument ?? "")
        case "f.change_workspace_title": return .changeWorkspaceTitle(argument ?? "")
        case "f.kill": return .kill
        case "f.lower": return .lower(argument)
        case "f.maximize": return .maximize
        case "f.menu": return .menu(argument ?? "")
        case "f.minimize": return .minimize
        case "f.move": return .move
        case "f.next_cmap": return .nextColormap
        case "f.next_key": return .nextKey(parseGroup(argument))
        case "f.next_workspace": return .nextWorkspace
        case "f.exit_session": return .exitSession
        case "f.lock_display": return .lockDisplay
        case "f.nop": return .nop
        // The Swift desktop (dtfile -desktop) draws the selection rectangle
        // itself; sys.dtwmrc still binds this on the root window.
        case "f.marquee_selection": return .nop
        case "f.occupy_all": return .occupyAllWorkspaces
        case "f.normalize": return .normalize
        case "f.normalize_and_raise": return .normalizeAndRaise(argument)
        case "f.post_wmenu": return .postWindowMenu
        case "f.post_rmenu": return .postRootMenu
        case "f.pack_icons": return .packIcons
        case "f.pass_keys": return .passKeys
        case "f.screen": return .screen(argument ?? "")
        case "f.send_msg":
            guard let argument, let number = parseNumber(argument) else { return .unknown(name, argument) }
            return .sendMessage(number)
        case "f.set_behavior": return .setBehavior
        case "f.invoke_command": return .invokeCommand(argument ?? "")
        case "f.prev_cmap": return .previousColormap
        case "f.prev_key": return .previousKey(parseGroup(argument))
        case "f.prev_workspace": return .previousWorkspace
        case "f.quit_mwm": return .quit
        case "f.raise": return .raise(argument)
        case "f.raise_lower": return .raiseLower
        case "f.refresh": return .refresh
        case "f.refresh_win": return .refreshWindow
        case "f.resize": return .resize
        case "f.restart": return .restart
        case "f.remove": return .removeFromWorkspace
        case "f.restore": return .restore
        case "f.restore_and_raise": return .restoreAndRaise
        case "f.separator": return .separator
        case "f.title": return .title
        default: return .unknown(name, argument)
        }
    }

    private static func parseNumber(_ text: String) -> UInt32? {
        let value = text.trimmingCharacters(in: .whitespaces)
        if value.hasPrefix("0x") || value.hasPrefix("0X") {
            return UInt32(value.dropFirst(2), radix: 16)
        }
        if value.count > 1, value.hasPrefix("0") {
            return UInt32(value.dropFirst(), radix: 8)
        }
        return UInt32(value, radix: 10)
    }

    private static func parseGroup(_ argument: String?) -> MwmWindowGroup {
        guard let argument else { return .default }
        var group: MwmWindowGroup = []
        for component in argument.lowercased().split(separator: "|", omittingEmptySubsequences: false) {
            switch component.trimmingCharacters(in: .whitespaces) {
            case "icon": group.insert(.icon)
            case "window": group.insert(.window)
            case "transient": group.insert(.transient)
            default: return .default
            }
        }
        return group.isEmpty ? .default : group
    }

    private static func isValidGroup(_ argument: String) -> Bool {
        let groups = argument.lowercased().split(separator: "|", omittingEmptySubsequences: false)
        return !groups.isEmpty && groups.allSatisfy {
            ["icon", "window", "transient"].contains($0.trimmingCharacters(in: .whitespaces))
        }
    }

    static func parseCCI(_ argument: String?) -> MwmAction? {
        guard let argument else { return nil }
        let parts = argument.split(maxSplits: 1, whereSeparator: { $0.isWhitespace }).map(String.init)
        guard let first = parts.first else { return nil }
        let modifiers: Set<String> = [
            "none", "inline", "cascade", "delimit", "delimit_inline",
            "delimit_cascade", "exclude",
        ]
        let modifier: String
        let entriesText: String
        if first.hasPrefix("<") {
            modifier = "none"
            entriesText = argument
        } else {
            guard modifiers.contains(first.lowercased()), parts.count == 2 else { return nil }
            modifier = first.lowercased()
            entriesText = parts[1]
        }
        let entries = entriesText.split(separator: ".", omittingEmptySubsequences: false).map {
            String($0).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !entries.isEmpty, entries.allSatisfy({ entry in
            guard entry.first == "<", entry.last == ">", entry.count > 2 else { return false }
            let name = entry.dropFirst().dropLast().trimmingCharacters(in: .whitespaces)
            return !name.isEmpty && (name == "*" || name.allSatisfy {
                $0.isLetter || $0.isNumber || $0 == "_" || $0 == " " || $0 == "\t"
            })
        }) else { return nil }
        return .cci(modifier: modifier, entries: entries)
    }
}
