# dtpdm-swift

The print setup dialog: printer, copies, orientation, two-sided printing,
page size, paper tray and banner page. It replaces `cde/programs/dtpdm`
and, with it, `cde/programs/dtpdmd`.

```sh
swift build
swift test
.build/debug/dtpdm -p Office          # keep the setup for Office
.build/debug/dtpdm -p Office a.txt    # print a.txt with it
```

Without files, OK keeps the setup for the user's later jobs
(`lpoptions -p printer -o ...`, in ~/.cups/lpoptions). With files, Print
sends them with it (`lp -d printer ...`). The page sizes and trays are the
printer's own (`lpoptions -l`).

`DtPdmCore` knows no X11: the setup, the saved options and the commands.

## Different from C

| C | here |
|---|---|
| an Xprint client: the setup became attributes of the print context of an Xprint server | the options of CUPS |
| dtpdmd, a daemon, started dtpdm for the Xprint server | not needed: programs start dtpdm themselves |
| -display, -window, -pdisplay, -pcontext | -p printer and files |
| page sizes and trays from the Xprint server | from the printer's PPD |
| pictures of the orientation and of the two sides | the names only |
