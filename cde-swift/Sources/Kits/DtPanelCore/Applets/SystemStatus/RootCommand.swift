/// Changes of the system are the work of root: such a command runs in a
/// terminal, where sudo, doas or su ask for the password.
public enum RootCommand {
    public static func argv(_ argv: [String]) -> [String] { Self.argv(argv) { CommandFinder.find($0) } }

    static func argv(_ argv: [String], find: (String) -> String?) -> [String] {
        for program in ["sudo", "doas"] {
            if let path = find(program) { return [path] + argv }
        }
        return [find("su") ?? "/usr/bin/su", "root", "-c", argv.map(ActionRegistry.shellQuote).joined(separator: " ")]
    }
}
