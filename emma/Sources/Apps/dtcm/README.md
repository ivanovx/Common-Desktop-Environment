# dtcm

Calendar in Swift. It replaces `cde/programs/dtcm`: the program `dtcm`, the
tools `dtcm_insert`, `dtcm_delete` and `dtcm_lookup`, the library
`libDtCmP`, the server `rpc.cmsd`, and `lib/csa` (the client library of that
server).

The calendar is a file, `~/.dt/calendars/<user>.ics` (iCalendar, RFC 5545),
so other programs can read and write it as well.

## Parts

| Part | What it does |
| --- | --- |
| `DtCmCore/CalendarEntry.swift` | An appointment or to-do: time, repeat, exceptions, privacy, reminders |
| `DtCmCore/Repeat.swift` | The repeat kinds of the editor, and how they expand into dates |
| `DtCmCore/ICalendar.swift` | Reads and writes iCalendar: VEVENT, VTODO, RRULE, EXDATE, VALARM |
| `DtCmCore/Callog.swift` | Reads the old `callog` files of `rpc.cmsd` (versions 4 and 5) |
| `DtCmCore/CalendarStore.swift` | The file: load, import, save, occurrences in a range, find |
| `DtCmCore/DateText.swift` | Dates `mm/dd/yy`, times `9:30am`, the texts of the tools |
| `DtCmCore/Terminal.swift`, `CommandLine.swift` | The shared code of `dtcm_insert`, `dtcm_delete` and `dtcm_lookup` |
| `dtcm/` | The window: day, week, month and year views, editors, Find, Go To Date, To Do list, reminders |

## Use

```
dtcm [-c calendar] [-v day|week|month|year] [-d mm/dd/yy] [-a file]
dtcm_insert [-c calendar] [-d mm/dd/yy] [-s 9:00am] [-e 10:00am] [-w what] [-r repeat] [-f for] [-a file]
dtcm_lookup [-c calendar] [-d mm/dd/yy] [-v day|week|month]
dtcm_delete [-c calendar] [-d mm/dd/yy] [-v day|week|month]
```

The calendar is a user name or the path of an `.ics` file. Without `-c` it
is your own. `dtcm_insert` with no options asks for each field, as the C
tool did.

The first time a user's calendar is opened and no `.ics` file exists, the
entries of `/var/spool/calendar/callog.<user>` are imported. File > Import
reads other `.ics` files or callog files.

`dtcm` reads the file again when another program changes it, for example
`dtcm_insert`.

## Different from C

| C | Swift |
| --- | --- |
| Entries are kept by the `rpc.cmsd` server, which is reached over RPC | Entries are in `~/.dt/calendars/<user>.ics` |
| Other users' calendars are opened over the network; the access list sets who may read or change them | No server: another calendar is any `.ics` file you can read. There is no access list, no group appointments and no Browse menu |
| The calendar name is `user@host` | The host part is ignored |
| Reminders come from the server | `dtcm` checks every 15 seconds while it runs. Beep, flash and popup work as before; mail runs `mail -s` |
| Print uses Xprint (`DtPrint`) | Not available; export or print the `.ics` file with another program |
| Options dialog (Properties) | Not ported. Hour display comes from the `hourDisplay` resource (12 or 24), the first view from `defaultView` |
| "Repeat on these days" in V4 callogs (any set of weekdays) | Imported as Weekly, unless the set is Mon–Fri, Mon/Wed/Fri or Tue/Thu |
| Help volumes | About message |
| Drag and drop of appointments; desktop bus messages | Not available. `dtcm_insert -a file` inserts an appointment file, `dtcm -a file` opens it in the editor |

## Tests

```
swift test
```

The tests cover repeats (skipped months, last weekday, leap years, jumps
far ahead), iCalendar in both directions and from other programs, folding,
both callog versions, dates and times, the text of `dtcm_lookup`, and the
import on first load.
