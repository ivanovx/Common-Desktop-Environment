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

## Required before it can replace C `dtsession`

- [ ] XSMP server over ICE: authentication, client registration, disconnection,
  save-yourself coordination, interaction negotiation, and shutdown callbacks.
- [ ] Read/write the CDE XSMP session database and preserve restart, clone,
  discard, working-directory, environment, client-ID, and workspace properties.
- [ ] Restore XSMP clients and legacy proxy clients in the correct startup order.
- [ ] Save and restore desktop resources, preferences, screen saver, audio, and
  keyboard state using CDE-compatible formats.
- [ ] Implement the CDE session dialog, confirmation flows, logout/restart,
  session selection, and user-visible failure reporting.
- [ ] Port screen locking, authentication/PAM integration, and lock recovery.
- [ ] Port system/user startup files, `dtsmcmd`, compatibility sessions, and
  first-login `sys.session` processing.
- [ ] Handle multiple X screens, X errors, display loss, and fallback to C
  `dtwm` when the selected manager exists but fails during startup.
- [ ] Add lifecycle and session-format tests, then exercise mixed C/Swift client
  sessions under Xvfb/Xephyr before relying on Swift session restore and logout.
