# ToolTalk Swift migration

The legacy C implementation in `cde/lib/tt` is still what CDE programs link
against and run. `make` builds this package too, and `make install` puts its
programs into `bin` with a `-swift` suffix (`ttsession-swift`,
`rpc.ttdbserver-swift`, `tt_type_comp-swift`, `ttauth-swift`, `tttrace-swift`,
`tttar-swift`, `ttdbck-swift`, `ttcp-swift`, `ttmv-swift`, `ttrm-swift`,
`ttrmdir-swift`) and `libtt-swift.so` into `lib` (rules in
`cde/programs/Makefile.am`). The C `libtt`, `ttsession` and tools are
replaced only after the test gate below passes.

The first program on the Swift client is `dtsession-swift`: it links the
`ToolTalkSwift` library (a path dependency on this package) for its session
requests and notices, and talks to whichever `ttsession` serves the display.
`ToolTalkSwift` re-exports `ToolTalkCore`, so such programs get the ToolTalk
types (`TtClass`, `TtScope`, `TtStatus`, ...) with one import.

## What is ported

| Area | Swift | Notes |
| --- | --- | --- |
| Wire protocol | `ToolTalkCore` | ONC RPC v2 with record marking, the XDR of `_Tt_string`, messages, patterns, signatures and the types database (XDR versions 1–4), `/tmp/.TT…` socket naming, ICE-auth cookies. |
| Session server | `ToolTalkServer`, `ttsession-swift` | Process tree, pattern matching and dispatch (concurrent), TT_START, ptype auto-start and queueing, file and context scopes, session properties, tracing. |
| Client library (Swift) | `ToolTalkSwift` | `ToolTalkClient` API, specs and the object database client, file joins, client-side tracing (`TT_TRACE_SCRIPT`). |
| C ABI (`libtt`) | `ToolTalkC`, product `tt-swift` (dynamic) | All 221 functions of `tt_c.h`, plus `tttk`, `ttdt`, `ttmedia` and `ttdnd`; see [C_API_COVERAGE.md](C_API_COVERAGE.md). |
| Object database | `ToolTalkDatabase`, `rpc.ttdbserver-swift` | The `_TT_DB_` RPC protocol; records kept as JSON in `<partition>/TT_DB/tt-swift.json`. |
| `tt_type_comp` | `tt_type_comp-swift` | Parser, checks, `-x -o -m -M -r -p -O -P -d -G -s`; uses `cpp` as before. |
| `ttauth` | `ttauth-swift` | Every command and option, with the same lock files. |
| `tttrace` | `tttrace-swift` | Command mode (`TT_TRACE_SCRIPT`) and session mode (`Session_Trace`). |
| `tttar` | `tttar-swift` | Same archive stream as C (archive version 1, XDR version 3), so archives move both ways; `tar(1)` is run without a shell. |
| `ttdbck` | `ttdbck-swift` | Inspects the JSON store; repairs (`-F -T -Z`) go through the database server. |
| `ttcp` `ttmv` `ttrm` `ttrmdir` | `ttcp-swift` … `ttrmdir-swift` | `ttcp` uses `tttar-swift` next to it, else `tttar` from `PATH`. |

Not ported: `ttrcp` (never built in CDE), `tt_type_comp -E` (old binary
format), DES authentication.

## Deliberate differences from C

- The object database is JSON, not NetISAM. There is no migration of existing
  `TT_DB` ISAM tables, and `ttdbck -I` has nothing to rebuild.
- Read access to an object no longer grants write access.
- `ttrm -r` and `ttrmdir` really destroy the objects (the C `can_rm` refused
  every path in those modes).
- `ttdbck` reports "no errors found" only when no spec is bad, and also reports
  objects without access information or without a file entry.
- Deleting a session keeps `_MODIFICATION_DATE`; the all-sessions list has no
  duplicates.
- `setObjectFile` needs write access; tttk desktop messages are addressed to
  the sender of the commission.
- The host name map does not follow chains; `tt_trace_control` only remembers
  the switch.
- Object ids do not quote NULs; the database listener accepts any peer.

## Test gate (before replacing the C implementation)

1. Mixed sessions: C clients linked with legacy `libtt` against
   `ttsession-swift`, and C clients linked with `tt-swift` against the legacy
   `ttsession`. (2026-12-19: `dtaction`, `tttrace`, `ttcp` and `dtstyle` work
   with `ttsession-swift`, which the login now starts. The other direction is
   untested.)
2. Desktop clients: `dtsession`, `dtfile`, `dtpad`, `dtwm` and actions working
   through the Swift session server.
3. Types: databases compiled by the C `tt_type_comp` loaded by Swift, and the
   other way round.
4. Database: `tttar`/`ttcp`/`ttmv`/`ttrm` on files with objects; restart of
   `rpc.ttdbserver-swift` keeps the data; `ttdbck` on a populated store.
5. Only then make `make install` build and install the Swift programs in place
   of the C ones.
