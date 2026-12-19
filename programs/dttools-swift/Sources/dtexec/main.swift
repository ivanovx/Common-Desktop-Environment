// dtexec: runs the command of an action for the programs that use libDtSvc.

import DtChildMonitor
import Foundation

let program = CommandLine.arguments.first ?? "dtexec"
guard let options = MonitorOptions(Array(CommandLine.arguments.dropFirst())) else {
    FileHandle.standardError.write(Data(MonitorOptions.usage(program).utf8))
    exit(0)
}
let monitor = ChildMonitor(options: options, program: program)
monitor.start()
withExtendedLifetime(monitor) { dispatchMain() }
