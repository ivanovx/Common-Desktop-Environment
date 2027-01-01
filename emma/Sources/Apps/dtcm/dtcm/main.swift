// dtcm: the Calendar. The entries live in ~/.dt/calendars/<user>.ics; the
// old calendar of rpc.cmsd (/var/spool/calendar/callog.<user>) is imported
// the first time.

import CX11
import DtCmCore
import Foundation
import enum DtSvcCore.ShortCommand
import MotifControls
import MotifDtSvc

// MARK: arguments: dtcm [-c calendar] [-v day|week|month|year] [-d date]
// [-a appointment file] [-display name] [-session file]

let program = (CommandLine.arguments.first as NSString?)?.lastPathComponent ?? "dtcm"
var calendarName: String?, display: String?, viewName: String?, dateText: String?, session: String?, appointment: String?
var words = Array(CommandLine.arguments.dropFirst())[...]
while let word = words.popFirst() {
    switch word {
    case "-c", "-calendar": calendarName = words.popFirst()
    case "-v", "-view": viewName = words.popFirst()
    case "-d", "-date": dateText = words.popFirst()
    case "-a": appointment = words.popFirst()
    case "-display": display = words.popFirst()
    case "-session": session = words.popFirst()
    case "-p": _ = words.popFirst()   // the printer of the C dtcm
    case "-h", "-help", "-?":
        print("Usage: \(program) [-c calendar] [-v day|week|month|year] [-d mm/dd/yy] [-a appointment file]\n\n"
              + "The calendar is a user name or an .ics file; yours is ~/.dt/calendars/$USER.ics.")
        exit(0)
    default:
        FileHandle.standardError.write(Data("\(program): unknown option \(word)\n".utf8))
        exit(1)
    }
}
guard let app = CalendarApp(display: display, name: "dtcm", className: "Dtcm") else {
    FileHandle.standardError.write(Data("\(program): unable to open display\n".utf8))
    exit(1)
}
var saved: [String: String] = [:]
if let session, let path = app.sessionFile(session), let text = try? String(contentsOfFile: path, encoding: .utf8) {
    for line in text.split(separator: "\n") {
        let kv = line.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
        if kv.count == 2 { saved[kv[0]] = kv[1] }
    }
}
let view = CalendarView(rawValue: (viewName ?? saved["view"] ?? app.resource("defaultView") ?? "month").lowercased()) ?? .month
let day = (dateText ?? saved["date"]).flatMap { app.text.day($0) } ?? Date()
app.start(calendarName: calendarName, view: view, day: day, appointment: appointment,
          x: saved["x"].flatMap { Int($0) }, y: saved["y"].flatMap { Int($0) })
