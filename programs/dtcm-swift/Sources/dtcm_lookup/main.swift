import DtCmCore
import Foundation

// dtcm_lookup: prints the appointments of a day, week or month
// (dtcm/cm_lookup.c with libDtCmP cm_tty_lookup).
let options = ToolOptions(Array(CommandLine.arguments.dropFirst()))
if options.bad != nil {
    FileHandle.standardError.write("Usage:\n\tdtcm_lookup [ -c calendar ][ -d <mm/dd/yy> ] [ -v view ]\n".data(using: .utf8)!)
    exit(1)
}
let text = DateText()
let store: CalendarStore
do { store = try options.store() } catch {
    FileHandle.standardError.write("\nCould not open calendar \"\(options.calendar ?? ToolOptions.user())\"\n".data(using: .utf8)!)
    exit(1)
}
guard let day = text.day(options.date ?? "") else {
    print("\nInvalid date specified: \(options.date ?? "")\n")
    exit(0)
}
let view = options.view ?? "day"
let listing = TerminalListing(text: text)
print(listing.lookup(listing.items(store, view: view, date: day), view: view, date: day), terminator: "")
