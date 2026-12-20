# dtsession Swift migration checklist

The reference implementation is `cde/programs/dtsession` (the original C
implementation remains available under `ude/dtsession` for comparison).

## Implemented in Swift

- [x] Separate `dtsession-swift` executable and package.
- [x] CDE `wmStartupCommand` / `panelStartupCommand` command-line overrides.
- [x] Resolve resources from `$XENVIRONMENT`, X server `RESOURCE_MANAGER`,
  `~/.Xresources`, and `~/.Xdefaults`.
- [x] Start and supervise the selected window manager and optional panel.
- [x] Terminate child processes on manager exit or session termination signal.
- [x] CDE `_DT_SM_WINDOW_INFO` / `_DT_SM_WM_PROTOCOL` / `_DT_WM_READY`
  handshake; launch the separate panel only after WM readiness.
- [x] Handle `_DT_WM_EXIT_SESSION` and run the user's session shutdown script.
- [x] Run the user's `sessionetc` startup script after WM/panel startup.
- [x] Disable `dtwm`/`dtwm-swift`'s built-in panel when external `dtpanel` is used.
- [x] Honor `Dtsession*waitWmTimeout` and fall back when the configured WM
  executable is missing.
- [x] Build and staged install as `dtsession-swift` beside C `dtsession`.
- [x] Select `dtsession-swift` from the generated CDE `Xsession` for normal
  sessions, with an explicit C override, missing-binary fallback, and C path
  retained for named-session restore.
- [x] Start an XSMP/ICE listener before launching session clients; publish
  `SESSION_MANAGER` in child environments and the root-window property.
- [x] Add per-transport MIT-MAGIC-COOKIE authentication and remove this
  manager's temporary ICE authority entries on exit.
- [x] Accept XSMP connections and handle client registration, reconnect-ID
  uniqueness among live clients, disconnection, properties, and interaction
  grants through a Swift-owned event loop.
- [x] Coordinate global SaveYourself and Phase2 requests, track completion and
  failure, send SaveComplete/Die, and propagate shutdown cancellation.
- [x] Persist restartable XSMP clients to the CDE Xrm `dtsession.db` format.
- [x] Restore saved local XSMP clients after the window manager is ready,
  passing the saved client ID, environment, and working directory.
- [x] Colour server (`ColorServer.swift`, `MotifColorCalculation.swift` in `DtSvcCore`):
  "Customize Data" selections, palettes, the "SDT Pixel Set" property.
- [x] Session paths (`SessionPaths.swift`): `-session`, `-norestore`,
  display-specific sessions, `.old` archives, `PruneSessionDirectory` with the
  backup's DiscardCommands.
- [x] `dtsession.db` in the C format, proxy clients included
  (`SessionDatabase.swift`); written only when the session is saved, not on
  every client change.
- [x] CDE 1.0 `dt.session` and first-login `sys.session` (`dtsmcmd` lines,
  `_DT_SESSION_HINTS` for dtwm) (`LegacySession.swift`).
- [x] `dt.settings` restore and save (`SessionSettings.swift`).
- [x] `dt.resources`, the `dtsession_res` xrdb load, `RestorePreferences`,
  `RestoreIndependentResources`, `OutputResource` (`SessionResources.swift`).
- [x] Start up and save order (`SessionManager.swift`): `SetupSaveState`,
  `_DT_SAVE_MODE`, `CompleteSave`, undo on cancelled shutdown.
- [x] Unit tests for the file formats, pruning and messages (`swift test`,
  also run by `make swift-check`).
- [x] Session window in Swift (`SessionWindow.swift`), replacing the C
  `DtsessionX11Bridge.c`: `_DT_SM_WINDOW_INFO`, `SESSION_MANAGER`,
  `_DT_SM_STATE_INFO`, `_DT_SM_SAVER_INFO`; dtwm's `_DT_SM_WM_PROTOCOL`
  (ready, exit, lock, window ack); dtstyle's `_DT_SM_STM_PROTOCOL` (save to
  home, restore default), state and saver changes, and the `_DT_SM_*_INFO`
  property notices that decide what `dt.settings` saves.
- [x] Pre-XSMP (proxy) clients (`ProxyClients.swift`): WM_SAVE_YOURSELF,
  WM_COMMAND and WM_CLIENT_MACHINE into `ProxyClient` records; the screens of
  XSMP clients from their windows (C looks only at SM_CLIENT_ID on the
  window; the client leader is asked too).
- [x] ToolTalk through `libs/tt-swift` (`SessionMessaging.swift`):
  Display_Lock, XSession_Exit (answered when the logout ends or is
  cancelled), Resources_Reload, Save_Session with its arguments, and the
  DtActivity_Beginning/_Began notices.

Deliberate differences from C:

- `dtsession.db` values are written with Xrm escapes (`\\`, `\n`), so a value
  with a line break no longer breaks the file; C reads them back unchanged.
- C writes `dtsessiondisplayResolution<n>` (missing `*` and `: `);
  `dtsession*displayResolution: <n>` is written here.
- C's prune looks for "curr." (an old `tempnam` prefix) and so never prunes
  backups of "current"; the full "<session>." prefix is used here.
- The colour server falls back to `Default.dp` and reads several
  `paletteDirectories`.

## Required before it can replace C `dtsession`

- [ ] Move XSMP/ICE callback handling, authentication-file updates, client and
  property storage, and save-phase state out of
  `Sources/DtsessionXSMPBridge/DtsessionXSMPBridge.c` into Swift using the
  system libSM/libICE APIs. Keep a C shim only for ABI operations that Swift
  cannot express directly.
- [ ] Restore remote (`-host`) clients: needs a command invoker replacement.
  Clients saved for screens other than 0 are skipped.
- [ ] The lock requests (dtwm, ToolTalk Display_Lock) arrive but only log a
  message until the screen lock is ported (stage 4).
- [ ] Implement the CDE session dialog, confirmation flows, logout/restart,
  session selection, and user-visible failure reporting.
- [ ] Port screen locking, PAM authentication, lock recovery, and failure-safe
  handling when lock startup fails.
- [ ] Handle multiple X screens, X errors, display loss, and fallback to C
  `dtwm` when the selected manager exists but fails during startup or never
  completes the readiness handshake.
- [ ] Match the C session database's locking, stale-record cleanup, client
  ordering, restart-style hints, and exact Xrm escaping semantics.
- [ ] Add lifecycle and session-format tests, then exercise mixed C/Swift client
  sessions under Xvfb/Xephyr before relying on Swift session restore and logout.

The XSMP server code has not been built or exercised against XSMP clients yet;
the checked items above describe implemented paths that still need runtime
verification. This package still contains one C bridge target (XSMP), so it is not a
complete C-to-Swift migration.
