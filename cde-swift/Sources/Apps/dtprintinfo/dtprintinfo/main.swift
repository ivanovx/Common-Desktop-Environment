// dtprintinfo: Print Manager, the printers and their jobs.

import DtPrintCore
import DtSvcCore
import DtwmCore
import Foundation
import MotifControls
import MotifDesktop
import MotifDtSvc

/// `-populate`: the actions of every printer in /etc/dt/appconfig/types (root only).
func populate(_ program: String) -> Int32 {
    guard getuid() == 0 else {
        FileHandle.standardError.write(Data("\(program): Only the root user can use the -populate option.\n".utf8))
        return 1
    }
    let language = ProcessInfo.processInfo.environment["LANG"]
    for printer in PrintSystem().printers() {
        let path = PrinterAction.systemPath(configuration: CDEPaths.configuration, language: language, queue: printer.name)
        let attributes = try? FileManager.default.attributesOfItem(atPath: path)
        guard ((attributes?[.size] as? NSNumber)?.intValue ?? 0) == 0 else { continue }
        do {
            try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
            try PrinterAction(queue: printer.name).text().write(toFile: path, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: path)
        } catch {
            FileHandle.standardError.write(Data("\(program): cannot write \(path)\n".utf8))
        }
    }
    return 0
}

let program = (CommandLine.arguments.first as NSString?)?.lastPathComponent ?? "dtprintinfo"
let arguments = Array(CommandLine.arguments.dropFirst())
if arguments.first == "-help" || arguments.first == "-?" {
    let queues = PrintSystem().printers().map { "\t \($0.name)" }.joined(separator: "\n")
    print("""
        dtprintinfo

            Starting dtprintinfo without any options, shows the LPDEST
            printer or the system default if LPDEST is not set.

        dtprintinfo -p <printer>

            To see a specific printer, use the -p option and one of
            the following print queue names:

        \(queues)

        dtprintinfo -all

            To see all printers, use the -all option.

        dtprintinfo -populate

            The -populate option is available only for root.  This
            option creates default printer actions for all printers
            in /etc/dt/appconfig/types/LANG.  If LANG is not defined,
            the actions are created in /etc/dt/appconfig/types/C.

        """)
    exit(0)
}
if arguments.first == "-populate" { exit(populate(program)) }
var display: String?
if let index = arguments.firstIndex(of: "-display"), index + 1 < arguments.count { display = arguments[index + 1] }
guard let app = PrintApp(display: display, name: "dtprintinfo", className: "Dtprintinfo") else {
    FileHandle.standardError.write(Data("\(program): unable to open display\n".utf8))
    exit(1)
}
app.start(arguments)
