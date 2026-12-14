import Foundation

private struct Options {
    var displayName: String?
    var showHelp = false

    static func parse(_ arguments: [String]) throws -> Options {
        var options = Options()
        var index = 0
        while index < arguments.count {
            switch arguments[index] {
            case "--display":
                index += 1
                guard index < arguments.count else {
                    throw CLIError.message("--display requires an X11 display name")
                }
                options.displayName = arguments[index]
            case "-h", "--help":
                options.showHelp = true
            default:
                throw CLIError.message("unknown option: \(arguments[index])")
            }
            index += 1
        }
        return options
    }
}

private enum CLIError: Error, CustomStringConvertible {
    case message(String)
    var description: String {
        if case .message(let value) = self { return value }
        return "invalid command line"
    }
}

do {
    let options = try Options.parse(Array(CommandLine.arguments.dropFirst()))
    if options.showHelp {
        print("""
        dtwm - Swift/Cairo CDE window manager

        Usage: dtwm [--display NAME] [--help]
        """)
    } else {
        let manager = try WindowManager(displayName: options.displayName)
        try manager.run()
    }
} catch {
    FileHandle.standardError.write(Data("dtwm: \(error)\n".utf8))
    exit(1)
}
