import Foundation

public enum WorkspaceCommand: Equatable, Sendable {
    case goTo(String)
    case action(MwmAction)

    public static func parse(_ request: String) -> WorkspaceCommand? {
        let parts = request.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefix = "f.goto_workspace"
        guard parts.hasPrefix(prefix) else {
            let tokens = parts.split(whereSeparator: \.isWhitespace).map(String.init)
            let action = MwmConfiguration.parseAction(tokens)
            if case .unknown = action { return nil }
            if action == .nop { return nil }
            return .action(action)
        }
        let tail = parts.dropFirst(prefix.count)
        guard let first = tail.first, first.isWhitespace else { return nil }
        let argument = tail.drop(while: { $0.isWhitespace })
        guard !argument.isEmpty else { return nil }
        if argument.first != "\"" {
            let name = String(argument)
            guard !name.contains(where: { $0.isWhitespace }) else { return nil }
            return .goTo(name)
        }

        var result = ""
        var escaped = false
        var index = argument.index(after: argument.startIndex)
        while index < argument.endIndex {
            let character = argument[index]
            if escaped {
                result.append(character)
                escaped = false
            } else if character == "\\" {
                escaped = true
            } else if character == "\"" {
                let trailing = argument[argument.index(after: index)...]
                guard !result.isEmpty, trailing.allSatisfy({ $0.isWhitespace }) else { return nil }
                return .goTo(result)
            } else {
                result.append(character)
            }
            index = argument.index(after: index)
        }
        return nil
    }
}
