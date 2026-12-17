# dtsession-swift

`dtsession-swift` is the Swift session supervisor selected by CDE `Xsession`
when installed. The original C `dtsession` in `cde/programs/dtsession` remains
installed for explicit fallback and named-session restore.

## Current port status

This package currently implements the session process-supervision slice:

- reads `Dtsession*wmStartupCommand` and `Dtsession*panelStartupCommand` from
  `$XENVIRONMENT`, the live X resource database (`xrdb -query`),
  `~/.Xresources`, and `~/.Xdefaults`;
- starts the desktop (`Dtsession*desktopStartupCommand`, by default
  `dtfile -desktop`; `none` switches it off) once the window manager is ready;
- accepts explicit `--wm`, `--panel`, `--desktop`, `--display`, and `--wm-timeout` options;
- starts configured commands without a shell and shuts sibling processes down
  when the window manager or a termination signal ends the session;
- publishes the CDE `_DT_SM_WINDOW_INFO` root property, waits for the
  `_DT_WM_READY` client message before starting the panel, and disables the
  duplicate in-window panel when the configured WM is `dtwm` or `dtwm-swift`;
- handles the WM's `_DT_WM_EXIT_SESSION` request and runs the user's
  `sessionetc` / `sessionexit` scripts;
- manages the XSMP/ICE server lifecycle from Swift, installs per-transport
  `MIT-MAGIC-COOKIE-1` entries in the ICE authority file, publishes
  `SESSION_MANAGER` to children and the X root window, accepts clients, keeps
  their XSMP properties in memory, writes restartable clients to the CDE Xrm
  `dtsession.db` format while retaining proxy-client records, and coordinates
  save-yourself/phase-two, interaction grants, shutdown cancellation,
  save-complete, and die messages;
- restores local restartable XSMP clients after the window manager is ready,
  including their saved `SM_CLIENT_ID`, working directory, and environment;
  it removes its temporary authority entries on shutdown;
- provides `--dry-run` to inspect startup resolution without launching the WM or panel.

It is **not yet a complete dtsession replacement**. Legacy proxy clients,
remote and multi-screen restores, and CDE lock and
logout UI, screen saver control, PAM/authentication, CDE resource restore and
legacy `dtsmcmd` startup-file semantics still need Swift implementations.
The protocol callback handling and X11 WM handshake are still implemented in
the package's `DtsessionXSMPBridge.c` and `DtsessionX11Bridge.c` files; see
[`TODO.md`](TODO.md) for the remaining C-to-Swift work.

## Build and use

```sh
swift build -c release --product dtsession-swift
.build/release/dtsession-swift --dry-run
```

The CDE integrated build installs this executable as both
`$CDE_INSTALLATION_TOP/bin/dtsession-swift` and the default `dtsession` command.
It also installs `config/dtsession-swift.resources`; user X resources override
those factory defaults. With no
`wmStartupCommand` resource, it prefers sibling `dtwm-swift`, then
`mwm-swift`, and falls back to C `dtwm` and `mwm` only when neither Swift WM
is available. The Swift panel's application menu discovers the Swift file
manager, text editor, terminal, and icon editor through installed desktop
entries.
Example resource for side-by-side startup testing:

```text
Dtsession*wmStartupCommand: /usr/dt/bin/dtwm-swift
Dtsession*panelStartupCommand: /usr/dt/bin/dtpanel
```

The installed CDE login `Xsession` starts `dtsession-swift` by default for a
normal session and exports `DT_CONFIG_PATH` for the Swift window manager. To select the C implementation for a user, add this line to
`~/.dtprofile`:

```sh
DTSESSION_IMPLEMENTATION=c; export DTSESSION_IMPLEMENTATION
```

If `dtsession-swift` is missing at login, `Xsession` falls back to C
`dtsession`. A login requesting a named session with `-session` also uses C
until named-session restore is ported. Swift is the default process supervisor,
but session restore, lock and logout UI, and other listed parity work remain
incomplete; keep the C fallback available for those workflows.

## Remaining migration work

See [`TODO.md`](TODO.md) for the parity checklist against
`cde/programs/dtsession`.
