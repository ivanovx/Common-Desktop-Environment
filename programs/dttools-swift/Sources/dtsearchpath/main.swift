// dtsearchpath: prints the search paths of the desktop for Xsession.

import DtSearchPaths
import Foundation
import ToolTalkSwift

func fail(_ text: String) -> Never {
    FileHandle.standardError.write(Data((text + "\n").utf8))
    exit(1)
}

let environment = ProcessInfo.processInfo.environment
guard let options = SearchPathOptions(Array(CommandLine.arguments.dropFirst()), shell: environment["SHELL"]) else {
    fail(SearchPathOptions.usage)
}

var home = environment["HOME"] ?? NSHomeDirectory()
if let user = options.user {
    guard let entry = getpwnam(user) else { fail("dtsearchpath: there is no user \"\(user)\"") }
    home = String(cString: entry.pointee.pw_dir)
} else {
    do { try SearchPaths.createHomeDirectories(home) } catch {
        FileHandle.standardError.write(Data("dtsearchpath: \(error.localizedDescription)\n".utf8))
    }
}

let paths = SearchPaths(options: options, environment: environment, home: home, remotePath: { host, path in
    // The other host knows where the file really is.
    guard let name = try? NetworkFileName.make(path, host: host) else { return nil }
    return try? NetworkFileName.path(name)
}, isDirectory: { path in
    var isDirectory: ObjCBool = false
    return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
})
let shows = options.isVerbose || options.user != nil
FileHandle.standardOutput.write(Data((shows ? paths.description : paths.commands).utf8))
