import DtCmCore
import Foundation

// dtcm_lookup: prints the appointments of a day, week or month
// (dtcm/cm_lookup.c with libDtCmP cm_tty_lookup).
let options = ToolOptions.ofProgram(usage: "dtcm_lookup [ -c calendar ][ -d <mm/dd/yy> ] [ -v view ]")
let text = DateText()
let store = options.requiredStore()
guard let day = text.day(options.date ?? "") else {
    print("\nInvalid date specified: \(options.date ?? "")\n")
    exit(0)
}
let view = options.view ?? "day"
let listing = TerminalListing(text: text)
print(listing.lookup(listing.items(store, view: view, date: day), view: view, date: day), terminator: "")
