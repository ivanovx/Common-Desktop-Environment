# dtprintinfo-swift

Print Manager: the printers of the system and the jobs that wait in them.
It replaces `cde/programs/dtprintinfo`.

```sh
swift build
swift test
.build/debug/dtprintinfo              # LPDEST, PRINTER or the default printer
.build/debug/dtprintinfo -p Office    # one printer
.build/debug/dtprintinfo -all         # every printer
dtprintinfo -populate                 # root: the printers' actions in /etc/dt/appconfig/types
```

`DtPrintCore` knows no X11. It reads what `lpstat` and `lpq` print in the
C locale (CUPS, LPRng and BSD lpd), and keeps the settings and the desktop
action of each printer. `PrintSystem` runs the commands, and tests replace
it with fixed output.

`dtprintinfo` is the window: the printers and, under the open ones, their
jobs, as large or small icons, names, or a table of details. The Selected
menu opens, closes, hides and cancels; Properties shows a job or changes the
label, icon and description of a printer (~/.dt/types/<printer>.dt). Set
Options and Find work as in C. The queues are read again every interval,
in the background. The settings go into the session.

## Different from C

| C | here |
|---|---|
| a C++ class library on Motif (libUI) | the form controls of cde-swift/Sources/Platform/CDEMotifBridge |
| the queues were read on the main thread, so the window stopped | they are read in the background |
| CUPS lpq output was parsed as LPRng; file names with spaces broke | CUPS, LPRng and BSD lpd output, names with spaces |
| no date for jobs of CUPS | the date and time from `lpstat -o` |
| the action called /usr/dt/bin/dtaction | `dtaction` from PATH |
| -edit (Desktop Printers) mode | not there; Properties changes a printer |
| Help opened the help volume | an About message |
