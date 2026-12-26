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
- accepts explicit `--wm`, `--panel`, `--desktop`, `--display`, and `--wm-timeout` options,
  and C dtsession's `-session` and `-norestore`;
- chooses the session to restore (`~/.dt/sessions/current` or `home`, a
  display-specific `~/.dt/<host:n>`, or the system `sys.session`), loads its
  resources through xrdb (`dt.resources`, `sys.resources`, `~/.Xdefaults`)
  and its X server settings (`dt.settings`), and runs the colour server that
  gives Motif programs their palette;
- starts configured commands without a shell and shuts sibling processes down
  when the window manager or a termination signal ends the session;
- publishes the CDE `_DT_SM_WINDOW_INFO` root property, waits for the
  `_DT_WM_READY` client message before starting a separate panel, and disables the
  duplicate in-window panel when the configured WM is `dtwm` or `dtwm-swift`;
- handles the WM's `_DT_WM_EXIT_SESSION` request and runs the user's
  `sessionetc` / `sessionexit` scripts;
- manages the XSMP/ICE server lifecycle from Swift, installs per-transport
  `MIT-MAGIC-COOKIE-1` entries in the ICE authority file, publishes
  `SESSION_MANAGER` to children and the X root window, accepts clients, keeps
  their XSMP properties in memory, and coordinates
  save-yourself/phase-two, interaction grants, shutdown cancellation,
  save-complete, and die messages;
- saves the session as C does: the old directory becomes `<session>.old`,
  `dtsession.db`, `dt.settings` and `dt.resources` are written, and backups
  beyond `Dtsession*numSessionsBackedup` are removed after their
  DiscardCommands run;
- restores the clients of `dtsession.db` (XSMP and proxy clients) or of a
  CDE 1.0 `dt.session`/`sys.session` after the window manager is ready,
  including their saved `SM_CLIENT_ID`, working directory, and environment;
  it removes its temporary authority entries on shutdown;
- provides `--dry-run` to inspect startup resolution without launching the WM or panel.

It answers dtwm and dtstyle on its session window (exit, save as home,
screen saver and lock timeouts, which settings to save) and the session
requests (`XSession_Exit`, `Save_Session`, `Resources_Reload`,
`Display_Lock`, and `org.freedesktop.ScreenSaver.Lock`) on the D-Bus session
bus through `CDEBus` in `cde-swift/Sources/Platform/CDEMessaging`; it starts
`dbus-daemon` for the session when there is no bus. Non-XSMP
clients are saved from their `WM_COMMAND`.

It is **not yet a complete dtsession replacement**. Remote and multi-screen
restores, CDE lock and logout UI, screen saver control and PAM/authentication
still need Swift implementations. The session code is built and unit tested
(`swift test`); a first trial in Xephyr (18.12.2026) started the palette,
dtwm, the desktop and the panel, and showed that one client dropping its XSMP
connection ended the session (fixed: the bridge now has its own ICE IO error
handler).
The XSMP server (ICE listeners, `.ICEauthority` cookies, the libSM callback
table, client properties and the save phases) is Swift in
`XSMPSessionServer.swift`, calling libSM/libICE directly; see
[`TODO.md`](TODO.md) for the remaining work.

Before any client starts, the session sets `GTK_CSD=0`,
`MOZ_GTK_TITLEBAR_DECORATION=system` and, when Qt's GTK 3 theme plugin is
installed, `QT_QPA_PLATFORMTHEME=gtk3`, so that dtwm frames GTK, Firefox and
Qt windows like all others. A value already in the environment is kept.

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
is available. The front panel is the one built into `dtwm`; a separate `dtpanel`
process is started only when `panelStartupCommand` (or `--panel`) names one, or
for a foreign window manager (`none` for no panel). The application menu discovers the Swift file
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
`dtsession`. The `-session` option of a login is passed on to the session
manager that starts. Swift is the default process supervisor,
but session restore, lock and logout UI, and other listed parity work remain
incomplete; keep the C fallback available for those workflows.

## Remaining migration work

See [`TODO.md`](TODO.md) for the parity checklist against
`cde/programs/dtsession`.
