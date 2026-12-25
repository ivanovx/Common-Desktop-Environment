import Foundation

/// The CDE 1.0 client file (`dt.session`) and the system default
/// `sys.session`, as `RestoreClients` of SmRestore.c reads them: each line
///
///     dtsmcmd [-host host] [-screen n] [-hints "hints"] -cmd "command"
///
/// starts `command` on screen `n`, on `host` when given, and the hints of
/// all lines go to dtwm in the _DT_SESSION_HINTS root property before it
/// starts. Other lines are ignored.
struct LegacySession {
    struct Command: Equatable {
        var arguments: [String]
        var screen: Int
    }

    struct RemoteCommand: Equatable {
        var host: String
        var command: String
        var screen: Int
    }

    var commands: [Command] = []
    var remoteCommands: [RemoteCommand] = []
    /// Per screen, in file order.
    var hints: [Int: [String]] = [:]

    /// `screens` is the number of screens saved; lines for other screens
    /// are dropped as in C. `defaultScreen` applies to a line without
    /// `-screen`.
    static func read(_ path: String, screens: Int, defaultScreen: Int = 0) -> LegacySession? {
        guard let data = FileManager.default.contents(atPath: path) else { return nil }
        return parse(String(decoding: data, as: UTF8.self), screens: screens, defaultScreen: defaultScreen)
    }

    static func parse(_ text: String, screens: Int, defaultScreen: Int = 0) -> LegacySession {
        var session = LegacySession()
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            var tokens = Tokenizer(Substring(line))
            guard tokens.next() == "dtsmcmd" else { continue }
            var host: String?, command: String?, hint: String?
            var screen = defaultScreen
            while let option = tokens.next() {
                switch option {
                case "-host": host = tokens.next()
                case "-cmd": command = tokens.next()
                case "-screen": screen = tokens.next().map { Int(atoi($0)) } ?? 0
                case "-hints": hint = tokens.next()
                default: break
                }
            }
            guard screen >= 0, screen < screens else { continue }
            if let hint { session.hints[screen, default: []].append(hint) }
            guard let command else { continue }
            if let host {
                session.remoteCommands.append(RemoteCommand(host: host, command: command, screen: screen))
            } else {
                let arguments = execArguments(command)
                if !arguments.isEmpty { session.commands.append(Command(arguments: arguments, screen: screen)) }
            }
        }
        return session
    }

    /// `CreateExecString`: the command split into words; a final "&" goes.
    static func execArguments(_ command: String) -> [String] {
        var tokens = Tokenizer(Substring(command))
        var result: [String] = []
        while let word = tokens.next() { result.append(word) }
        if result.last == "&" { result.removeLast() }
        return result
    }

    /// The _DT_SESSION_HINTS value for one screen: the count in a five
    /// character field, a newline, then one hint per line.
    static func hintsProperty(_ hints: [String]) -> [UInt8] {
        var bytes = Array("     \n".utf8)
        for hint in hints { bytes += Array(hint.utf8) + [10] }
        let count = Array(String(hints.count).utf8)
        for (index, byte) in count.enumerated() where index < bytes.count { bytes[index] = byte }
        return bytes
    }

    /// `GetSmartString`: a word ends at white space; a word that starts
    /// with a double quote runs to the matching quote, keeps its inner
    /// spaces and loses the trailing ones. Inside quotes, a backslash
    /// before a quote is removed (one level of nesting); any other
    /// backslash stays, as C leaves it "sacred".
    struct Tokenizer {
        private var rest: Substring

        init(_ text: Substring) { rest = text }

        mutating func next() -> String? {
            rest = rest.drop(while: { $0 == " " || $0 == "\t" || $0 == "\r" || $0 == "\n" })
            guard let first = rest.first else { return nil }
            if first != "\"" {
                let word = rest.prefix(while: { !($0 == " " || $0 == "\t" || $0 == "\r" || $0 == "\n") })
                rest = rest.dropFirst(word.count)
                return String(word)
            }
            rest = rest.dropFirst()
            var word = ""
            while let character = rest.first, character != "\"" {
                rest = rest.dropFirst()
                if character == "\\" {
                    let run = rest.prefix(while: { $0 == "\\" })
                    if rest.dropFirst(run.count).first == "\"" {
                        word += String(run) + "\""
                        rest = rest.dropFirst(run.count + 1)
                        continue
                    }
                }
                word.append(character)
            }
            if !rest.isEmpty { rest = rest.dropFirst() }
            while let last = word.last, last == " " || last == "\t" { word.removeLast() }
            return word
        }
    }
}
