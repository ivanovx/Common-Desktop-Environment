# dtsession-swift

`dtsession-swift` is the Swift session supervisor selected by CDE `Xsession`
when installed. The original C `dtsession` in `cde/programs/dtsession` remains
installed for explicit fallback and named-session restore.

## Current port status

This package currently implements the session process-supervision slice:

- reads `Dtsession*wmStartupCommand` and `Dtsession*panelStartupCommand` from
  `$XENVIRONMENT`, the live X resource database (`xrdb -query`),
  `~/.Xresources`, and `~/.Xdefaults`;
- accepts explicit `--wm`, `--panel`, `--display`, and `--wm-timeout` options;
- starts configured commands without a shell and shuts sibling processes down
  when the window manager or a termination signal ends the session;
- publishes the CDE `_DT_SM_WINDOW_INFO` root property, waits for the
  `_DT_WM_READY` client message before starting the panel, and disables the
  duplicate in-window panel when the configured WM is `dtwm` or `dtwm-swift`;
- handles the WM's `_DT_WM_EXIT_SESSION` request and runs the user's
  `sessionetc` / `sessionexit` scripts;
- starts a Swift-owned XSMP/ICE server, installs per-transport
  `MIT-MAGIC-COOKIE-1` entries in the ICE authority file, publishes
  `SESSION_MANAGER` to children and the X root window, accepts clients, keeps
  their XSMP properties in memory, and coordinates save-yourself/phase-two,
  interaction grants, shutdown cancellation, save-complete, and die messages;
  it removes its temporary authority entries on shutdown;
- provides `--dry-run` to inspect startup resolution without launching the WM or panel.

It is **not yet a complete dtsession replacement**. XSMP client properties are
not yet written to the CDE session database or restored across logins, and CDE lock and
logout UI, screen saver control, PAM/authentication, CDE resource restore and
legacy `dtsmcmd` startup-file semantics still need Swift implementations.
Until those parts are ported and validated, keep the original C `dtsession`
as the default for normal sessions.

## Build and use

```sh
swift build -c release --product dtsession-swift
.build/release/dtsession-swift --dry-run
```

The CDE integrated build installs this executable as
`$CDE_INSTALLATION_TOP/bin/dtsession-swift`, alongside C `dtsession`. With no
`wmStartupCommand` resource, it prefers sibling `dtwm-swift`, then falls back
to C `dtwm` and `mwm`.
Example resource for side-by-side startup testing:

```text
Dtsession*wmStartupCommand: /usr/dt/bin/dtwm-swift
Dtsession*panelStartupCommand: /usr/dt/bin/dtpanel
```

The CDE login `Xsession` starts `dtsession-swift` by default. To use the C
implementation for a user, add this line to `~/.dtprofile`:

```sh
DTSESSION_IMPLEMENTATION=c; export DTSESSION_IMPLEMENTATION
```

If `dtsession-swift` is missing at login, `Xsession` falls back to C
`dtsession`. A login requesting a named session with `-session` also uses C
until named-session restore is ported.

## Remaining migration work

See [`TODO.md`](TODO.md) for the parity checklist against
`cde/programs/dtsession`.
