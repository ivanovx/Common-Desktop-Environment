# dttools-swift

The small CDE programs on top of `cde-swift/Sources/Core/CDECore`. They have the names and
options of the C programs that they replace.

| Program | What it does | Different from C |
|---|---|---|
| `dtaction` | Runs an action | `-user` asks for the password with `su` in a terminal. `-timeout n` is accepted and ignored. Actions on another host are not supported |
| `dtexec` | Stands between libDtSvc and the command of an action | Needed only by the programs that are still in C; `dtaction` does not use it |
| `dtdbcache` | Checks the `.dt` files, answers `DtDtsCache` | Writes no cache: the Swift programs read the files, libDtSvc does it without a cache |
| `dtdspmsg` | Prints a message of a catalog | `%10$s` and above work |
| `dterror` | Shows a message in a window | Was the dtksh script `dterror.ds` |
| `dtsearchpath` | Prints the search paths for `Xsession` | Quotes values for the shell; `-u` makes no directories |
| `dtappgather` | Fills the Application Manager of the session | Gives up root before it uses anything that the user chose. Uses `/var/dt` only |

`dtappgather` is installed setuid root. `0010.dtpaths` and `0030.dttmpdir` are
still in `utils/dtsearchpath`.

    swift build
    swift test
