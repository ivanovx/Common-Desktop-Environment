import Foundation

/// EXEC_STRING: "$1" in the command of the dialog is "%Arg_1%" in the
/// database, and the prompt goes with the first argument: %Arg_1"File:"%.
public enum ExecString {
    /// `MakeExecString`.
    public static func make(_ command: String, prompt: String = "") -> String {
        var result = "", promptDone = prompt.isEmpty
        var characters = command[...]
        while let first = characters.first {
            characters = characters.dropFirst()
            guard first == "$", let next = characters.first, next == "*" || ("1"..."9").contains(next) else {
                result.append(first)
                continue
            }
            characters = characters.dropFirst()
            result += next == "*" ? "%Args" : "%Arg_\(next)"
            if !promptDone {
                result += "\"\(prompt)\""
                promptDone = true
            }
            result += "%"
        }
        return result
    }

    /// `ProcessExecString`: the command with $ variables and the prompt.
    public static func split(_ exec: String) -> (command: String, prompt: String) {
        var command = "", prompt = ""
        var rest = exec[...]
        while let start = rest.range(of: "%Arg") {
            command += rest[..<start.lowerBound]
            let after = rest[start.upperBound...]
            // %Arg_N, %Args, each perhaps with "prompt", up to the closing %.
            var cursor = after.startIndex, variable: String?
            if after.first == "_", let digit = after.dropFirst().first, ("1"..."9").contains(digit) {
                variable = "$\(digit)"
                cursor = after.index(after.startIndex, offsetBy: 2)
            } else if after.first == "s" {
                variable = "$*"
                cursor = after.index(after: after.startIndex)
            }
            var tail = after[cursor...]
            if variable != nil, tail.first == "\"", let close = tail.dropFirst().firstIndex(of: "\"") {
                let text = String(tail[tail.index(after: tail.startIndex)..<close])
                if prompt.isEmpty { prompt = text }
                tail = tail[tail.index(after: close)...]
            }
            if let variable, tail.first == "%" {
                command += variable
                rest = tail.dropFirst()
            } else {
                command += "%Arg"
                rest = after
            }
        }
        command += rest
        return (command, prompt)
    }
}
