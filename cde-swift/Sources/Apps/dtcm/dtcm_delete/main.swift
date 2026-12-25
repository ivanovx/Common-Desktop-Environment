import DtCmCore
import Foundation

// dtcm_delete: lists the appointments of a view and deletes the chosen
// ones; for a repeating one it asks how much (cm_delete.c, cm_tty_delete).
let options = ToolOptions(Array(CommandLine.arguments.dropFirst()))
if options.bad != nil {
    FileHandle.standardError.write("Usage:\n\tdtcm_delete [ -c calendar ][ -d <mm/dd/yy> ] [ -v view ]\n".data(using: .utf8)!)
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
    exit(1)
}
let view = options.view ?? "day"
let listing = TerminalListing(text: text)
while true {
    let items = listing.items(store, view: view, date: day)
    print(listing.lookup(items, view: view, date: day), terminator: "")
    if items.isEmpty { break }
    print("Item to delete (number)? ", terminator: "")
    guard let line = readLine(), let n = Int(line.trimmingCharacters(in: .whitespaces)),
          n >= 1, n <= items.count else { break }
    let item = items[n - 1]
    var answer = "1"
    if item.entry.repeats != .once {
        print("The appointment '\(item.entry.title)' is part of a repeating series.  Do you want to:"
              + "\n\t1.  Delete all of them\n\t2.  Delete this one only\n\t3.  Delete forward"
              + "\n\t4.  Cancel\n\tOption [1-4]: ", terminator: "")
        answer = readLine()?.trimmingCharacters(in: .whitespaces) ?? "4"
        print("")
    }
    switch answer.prefix(1) {
    case "1": store.remove(uid: item.entry.uid)
    case "2": store.remove(uid: item.entry.uid, occurrence: item.start)
    case "3": store.remove(uid: item.entry.uid, from: item.start)
    default: continue
    }
    do { try store.save() } catch {
        print("Could not delete appointment: \(item.entry.title)")
        exit(1)
    }
}
