# dtsession

The session manager: it starts the window manager, the desktop and the
programs of the last session, saves and ends them, and locks the screen. How
it works, with diagrams: [docs/session.md](../../../../docs/session.md).

- **Start.** Chooses the session (`~/.dt/sessions/current`, `home`, a
  display-specific one, or the system's), loads its resources through xrdb and
  its X server settings, starts D-Bus when there is none, then the window
  manager, and after `_DT_WM_READY` the saved programs, `dtfile -desktop`, XDG
  autostart and `sessionetc`.
- **Save and end.** XSMP clients (`XSMPSessionServer`) and older clients with
  `WM_COMMAND` (`ProxyClients`) go into `dtsession.db`; settings and resources
  into `dt.settings` and `dt.resources`. Nothing of the session is left
  running (`SessionGuardian`).
- **Lock.** `ScreenLocker` runs `dtlock` and starts it again until the user
  has typed the password. `IdleScreen` runs the screen savers and locks after
  the time set in the Style Manager.
- **Requests.** dtwm and dtstyle talk to `SessionWindow`; other programs use
  D-Bus: `XSession_Exit`, `Save_Session`, `Resources_Reload`, `Display_Lock`,
  `org.freedesktop.ScreenSaver.Lock`.
- **Colours.** `ColorServer` gives Motif programs their palette.

Threads: signals and ended programs come through one `SessionSignals`; the
session window has its own loop. While the session runs, nothing polls.

Before any client starts, the session sets `GTK_CSD=0`,
`MOZ_GTK_TITLEBAR_DECORATION=system` and, when Qt's GTK 3 theme plugin is
installed, `QT_QPA_PLATFORMTHEME=gtk3`, so that dtwm frames GTK, Firefox and
Qt windows like all others. A value already in the environment is kept.

## Use

```sh
swift build -c release --product dtsession-swift
.build/release/dtsession-swift --dry-run
```

`--dry-run` shows what would start. Options: `--wm`, `--panel`, `--desktop`,
`--display`, `--wm-timeout`, `-session`, `-norestore`. It is installed as
`dtsession` and `dtsession-swift`; `dtsession-swift.resources` holds the
defaults, which the user's X resources override.

What is left: [`TODO.md`](TODO.md).
