import DtCmCore
import Foundation

// dtcm_insert: adds an appointment from the options, from an appointment
// file (-a), or by asking for each field when no option is given
// (cm_insert.c, cm_tty_insert).
let arguments = Array(CommandLine.arguments.dropFirst())
var options = ToolOptions(arguments)
if options.bad != nil {
    FileHandle.standardError.write(("Usage:\n\tdtcm_insert [ -c calendar ] [-d <mm/dd/yy>] [ -v view ]\n"
        + "                   [-w what string] [-s <HH:MMam/pm>] [-e <HH:MMam/pm>]\n"
        + "                   [-r repeat] [-f for] [-a appointment file]\n").data(using: .utf8)!)
    exit(1)
}
let text = DateText()
let now = Date()

func ask(_ prompt: String, _ defaultValue: String) -> String {
    print(prompt.replacingOccurrences(of: "%s", with: defaultValue), terminator: "")
    let line = readLine() ?? ""
    return line.isEmpty ? defaultValue : line
}

if let file = options.file {
    guard let content = CalendarStore.read(file) else {
        FileHandle.standardError.write("Could not read \(file)\n".data(using: .utf8)!)
        exit(1)
    }
    let f = Insert.fields(ofAppointment: content)
    options.date = options.date ?? f["date"]
    options.start = options.start ?? f["start"]
    options.end = options.end ?? f["end"]
    options.repeats = options.repeats ?? f["repeat"]
    options.count = options.count ?? f["for"]
    options.what = options.what ?? f["what"]
} else if arguments.isEmpty {
    print("Please enter the information for the appointment you wish to add.\nDefaults will be shown in parentheses.")
    options.calendar = ask("Calendar (%s): ", ToolOptions.user())
    options.date = ask("Date (%s): ", text.short(now))
    while true {
        let s = ask("Start (%s): ", text.time(of: now))
        if text.time(s) != nil || s.lowercased() == "none" { options.start = s; break }
        print("You have entered an invalid time.  Please try again:")
    }
    let startSeconds = text.time(options.start ?? "")
    let defaultEnd = startSeconds.map { text.time(of: text.at(now, seconds: $0 + 3600)) } ?? "None"
    options.end = ask("End (%s): ", defaultEnd)
    options.repeats = ask("Repeat (%s): ", "One Time")
    if options.repeats?.lowercased() != "one time" { options.count = ask("For (%s): ", "no default") }
    print("What (you may enter up to 5 lines, use ^D to finish):")
    var lines: [String] = []
    while lines.count < 5, let l = readLine(), !l.isEmpty { lines.append(l) }
    options.what = lines.joined(separator: "\n")
}

let store: CalendarStore
do { store = try options.store() } catch {
    FileHandle.standardError.write("\nCould not open calendar \(options.calendar ?? ToolOptions.user())\n".data(using: .utf8)!)
    exit(1)
}
do {
    let count = options.count == "no default" ? nil : options.count
    let entry = try Insert.entry(date: options.date, start: options.start, end: options.end,
                                 repeats: options.repeats, count: count, what: options.what, text: text, now: now)
    store.put(entry)
    try store.save()
    let listing = TerminalListing(text: text)
    let view = options.view ?? "day"
    print(listing.lookup(listing.items(store, view: view, date: entry.start), view: view, date: entry.start),
          terminator: "")
} catch let problem as Insert.Problem {
    print("\(problem)")
    exit(1)
} catch {
    FileHandle.standardError.write("Could not save the calendar: \(error)\n".data(using: .utf8)!)
    exit(1)
}
