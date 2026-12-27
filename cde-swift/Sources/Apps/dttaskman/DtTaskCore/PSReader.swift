import DtSvcCore
import Foundation

/// The processes of the BSDs, from ps(1). It does not tell the swap of one
/// process.
struct PSReader: Sendable {
    private static let columns = ["pid", "ppid", "uid", "state", "rss", "time", "lstart", "command"].flatMap { ["-o", $0 + "="] }

    func entries() -> [ProcessEntry] { Self.parse(run(["-axww"])) }

    func identity(_ pid: Int32) -> ProcessIdentity? { Self.parse(run(["-ww", "-p", String(pid)])).first?.identity }

    private func run(_ arguments: [String]) -> String {
        // The dates are in the language of the session otherwise.
        let environment = ProcessInfo.processInfo.environment.merging(["LC_ALL": "C"]) { $1 }
        return ShortCommand.run("/bin/ps", arguments + Self.columns, capture: true, quietErrors: true,
                                environment: environment)?.text ?? ""
    }

    static func parse(_ output: String) -> [ProcessEntry] {
        output.split(whereSeparator: \.isNewline).compactMap { line in
            // The start is five words: "Sat Dec 27 11:28:00 2026".
            let words = line.split(maxSplits: 11, whereSeparator: \.isWhitespace)
            guard words.count == 12, let pid = Int32(words[0]), let parent = Int32(words[1]), let user = UInt32(words[2]),
                  let state = words[3].first, let memory = Int(words[4]) else { return nil }
            let command = words[11].trimmingCharacters(in: .whitespaces)
            let isKernel = parent == 0 && command.hasPrefix("[")
            // What the processors do when there is nothing to do.
            if isKernel, command.hasPrefix("[idle") { return nil }
            let program = command.split(separator: " ").first.map(String.init) ?? command
            let name = isKernel ? command.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
                : program.split(separator: "/").last.map(String.init) ?? program
            return ProcessEntry(identity: ProcessIdentity(pid: pid, start: words[6...10].joined(separator: " ").hashValue),
                                name: name, command: command, user: user, state: state, memory: memory * 1024, swap: nil,
                                cpuTime: seconds(words[5]), isKernel: isKernel)
        }
    }

    /// "[days-][hours:]minutes:seconds"
    static func seconds(_ text: Substring) -> Double {
        let parts = text.split(separator: "-")
        let days = parts.count > 1 ? Double(parts[0]) ?? 0 : 0
        return days * 86_400 + (parts.last ?? "").split(separator: ":").reduce(0) { $0 * 60 + (Double($1) ?? 0) }
    }
}
