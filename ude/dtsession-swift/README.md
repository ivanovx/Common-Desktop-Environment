# dtsession-swift

`dtsession-swift` is a side-by-side Swift implementation track for the CDE
session manager. The original C `dtsession` in `cde/programs/dtsession` remains
the default and is not overwritten.

## Current port status

This package currently implements the session process-supervision slice:

- reads `Dtsession*wmStartupCommand` and `Dtsession*panelStartupCommand` from
  `$XENVIRONMENT`, `~/.Xresources`, and `~/.Xdefaults`;
- accepts explicit `--wm`, `--panel`, and `--display` options;
- starts configured commands without a shell and shuts sibling processes down
  when the window manager or a termination signal ends the session;
- provides `--dry-run` to inspect startup resolution without launching X clients.

It is **not yet a complete dtsession replacement**. XSMP/ICE server support,
save and restore of client state, session database compatibility, CDE lock and
logout UI, screen saver control, PAM/authentication, resource loading, and
legacy `dtsmcmd` startup-file semantics still need Swift implementations.
Until those parts are ported and validated, use the original C `dtsession` for
normal sessions.

## Build and use

```sh
swift build -c release --product dtsession-swift
.build/release/dtsession-swift --dry-run
```

The CDE integrated build installs this executable as
`$CDE_INSTALLATION_TOP/bin/dtsession-swift`, alongside C `dtsession`.
Example resource for side-by-side startup testing:

```text
Dtsession*wmStartupCommand: /usr/dt/bin/dtwm-swift
Dtsession*panelStartupCommand: /usr/dt/bin/dtpanel
```
