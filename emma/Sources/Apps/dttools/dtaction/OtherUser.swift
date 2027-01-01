// `dtaction -user`: the action as another user.
//
// The C program was made to be setuid root: it read the password in a window
// of its own and compared it with the one in /etc/passwd, where no system has
// it any more. Here su asks for the password, in a terminal; so this program
// needs no privileges, and su keeps its own log.

import DtSvc
import DtSvcCore
import Foundation

enum OtherUser {
    enum Change {
        /// This program goes on, now as the user.
        case done
        /// Another one does the work.
        case command(CommandPlan)
        case failed(String)
    }

    static func become(_ name: String, _ arguments: DtActionArguments, environment: inout Environment) -> Change {
        guard let entry = getpwnam(name)?.pointee else {
            return .failed("The user '\(name)' is an unknown user name.\n\nThe requested action will not be executed.")
        }
        if entry.pw_uid == getuid() { return .done }
        guard getuid() == 0 else {
            let own = (try? FileManager.default.destinationOfSymbolicLink(atPath: "/proc/self/exe")) ?? Bundle.main.executablePath ?? "dtaction"
            let command = "exec " + ShellQuoting.join([own] + arguments.withoutUser)
            return .command(CommandPlan(
                arguments: ["su", name, "-c", command], window: .terminal,
                title: "\(arguments.action ?? "dtaction") (\(name))",
                directory: FileManager.default.currentDirectoryPath))
        }
        guard initgroups(name, entry.pw_gid) == 0, setgid(entry.pw_gid) == 0, setuid(entry.pw_uid) == 0 else {
            return .failed("The user '\(name)' cannot run the action: \(String(cString: strerror(errno)))")
        }
        environment["HOME"] = String(cString: entry.pw_dir)
        environment["USER"] = name
        environment["LOGNAME"] = name
        return .done
    }
}
