// dtexec: runs the command of an action for the programs that use libDtSvc.

import CDEWork
import DtChildMonitor
import Foundation

let program = CommandLine.arguments.first ?? "dtexec"
guard let options = MonitorOptions(Array(CommandLine.arguments.dropFirst())) else {
    FileHandle.standardError.write(Data(MonitorOptions.usage(program).utf8))
    exit(0)
}
let loop = SerialLoop(forThisThread: ())
let monitor = ChildMonitor(options: options, program: program, loop: loop)
monitor.start()
withExtendedLifetime(monitor) { loop.run() }
