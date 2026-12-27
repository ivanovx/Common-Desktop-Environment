// From an EXEC_STRING to the words of a command (DtSvc CmdUtility.c,
// `_DtCmdStringToArrayOfStrings`). There is no shell in between unless the
// action names one.
//
// C put the arguments in the string first and split it after that, so a
// blank or a quote in a file name changed the command. Here the string is
// split as it was written and an argument goes whole into its word. Where
// that word is the code of a shell (`sh -c '…'`), the argument is also quoted
// for that shell.
public enum ShellQuoting {
    /// `text` as one word of a shell command.
    public static func quote(_ text: String) -> String {
        let safe = !text.isEmpty && text.utf8.allSatisfy { c in
            switch c {
            case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "A")...UInt8(ascii: "Z"),
                 UInt8(ascii: "0")...UInt8(ascii: "9"): true
            default: "/._-+,:@%=".utf8.contains(c)
            }
        }
        return safe ? text : "'" + escape(text, in: "'") + "'"
    }

    /// `text` inside quotes that are already open.
    static func escape(_ text: String, in quote: Character) -> String {
        if quote == "'" { return text.split(separator: "'", omittingEmptySubsequences: false).joined(separator: "'\\''") }
        var result = ""
        for c in text {
            if "\\\"$`".contains(c) { result.append("\\") }
            result.append(c)
        }
        return result
    }

    public static func join(_ words: [String]) -> String { words.map(quote).joined(separator: " ") }
}
