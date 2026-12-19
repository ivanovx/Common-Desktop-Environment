// dtappgather: fills the Application Manager of this session.

import DtAppGathering
#if canImport(Glibc)
import Glibc
#else
import Darwin
#endif

// A file opened later must not become the standard error.
while true {
    let descriptor = open("/dev/null", O_RDWR)
    if descriptor > 2 { close(descriptor) }
    if descriptor < 0 || descriptor > 2 { break }
}
umask(0o022)

var retains = false
for argument in CommandLine.arguments.dropFirst() {
    switch argument {
    case "-v": break // never showed anything
    case "-r": retains = true
    default:
        fputs("Usage: dtappgather [ -v | -r ]\n", stderr)
        exit(1)
    }
}

func variable(_ name: String) -> String? {
    guard let value = getenv(name), value.pointee != 0 else { return nil }
    return String(cString: value)
}

let user = getuid(), hasPrivileges = geteuid() == 0
// With privileges only the place that is built in: the variable is the user's.
let top = (hasPrivileges ? nil : variable("CDE_LOGFILES_TOP")) ?? "/var/dt"
let session = AppGathering.sessionName(variable("DTUSERSESSION"))
do {
    try AppGathering.prepare(top: top, session: session, user: hasPrivileges ? user : nil, group: getgid())
    try AppGathering.dropPrivileges()
    let data = variable("CDE_DATA_TOP") ?? variable("CDE_INSTALLATION_TOP") ?? "/usr/dt"
    try AppGathering.gather(into: "\(top)/appconfig/appmanager/\(session)", path: variable("DTAPPSEARCHPATH") ?? "",
                            language: variable("LANG") ?? "C", factory: data + "/appconfig/appmanager", retains: retains)
} catch {
    AppGathering.complain(error)
    exit(1)
}
