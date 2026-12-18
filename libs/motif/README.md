# mwm / dtwm Swift

Swift + Cairo reimplementation of the CDE Motif window manager. This package is
kept in the Motif Window Manager directory alongside the original C sources,
which remain available for reference.

## Linux build and test

Requires Swift 6, X11, Xt, Motif (`libXm`), X Session Management (`libSM`), ICE
(`libICE`) and Xpm development headers, Cairo with Xlib support, and
`pkg-config`.

Debian/Ubuntu packages:

```sh
sudo apt install libx11-dev libxt-dev libmotif-dev libsm-dev libice-dev libxpm-dev libxext-dev libcairo2-dev pkg-config
```

Fedora/RHEL packages:

```sh
sudo dnf install libX11-devel libXt-devel motif-devel libSM-devel libICE-devel libXpm-devel libXext-devel cairo-devel pkgconf-pkg-config
```

The Swift package is Linux-only.

```sh
swift test
swift build -c release
```

The Swift package exposes `mwm`, `dtwm`, and `dtwm-swift` executable product
names. They run the same Swift implementation. CDE `make`/`make install` builds
and installs Swift as the default `mwm` and `dtwm` commands, plus `-swift`
aliases. The legacy C sources and their CMake build are no longer part of this
directory; they remain in the git history and upstream at
<https://github.com/cdesktopenv/mwm>.

Source ownership and dependency direction are documented in
[`ARCHITECTURE.md`](ARCHITECTURE.md). Swift sources are grouped by MWM core,
CDE extensions, runtime, window management, rendering, front panel, dialogs,
and theme.

The MWM CLI supports `-display`, named `-screens`, `-multiscreen`, `-name`,
`-xrm`, common Xt color/synchronous flags, and `--screens` for explicit screen
indices. Resource loading includes app-default files, `.Xdefaults` fallback,
`RESOURCE_MANAGER`, `XENVIRONMENT`, and command-line overrides.

Run it only inside a test X server/session, for example Xephyr:

```sh
Xephyr :2 -screen 1280x800 &
DISPLAY=:2 swift run dtwm
```

## Current prototype

See [`TODO.md`](TODO.md) for the prioritized remaining work and
[`MIGRATION_STATUS.md`](MIGRATION_STATUS.md) for the current C-to-Swift module
inventory.

These are partial implementations, not claims of complete protocol or behavior
compatibility. Runtime parity with the original window manager is unverified.

- X11 root-window ownership, existing-window adoption, reparenting, and
  MapRequest/ConfigureRequest handling.
- Cairo-rendered blue-gray gradient title bars, beveled frames, and compact
  rectangular minimize/maximize/close controls. The intended visual direction
  is GNOME 2 / GTK2 Clearlooks; the current renderer is only a partial match.
- Click-to-focus, title-bar move, eight-edge resize, minimize, maximize, and
  restore.
- Basic ICCCM `WM_STATE`, `WM_NORMAL_HINTS` size limits and increments, and
  `WM_DELETE_WINDOW`/`WM_TAKE_FOCUS` handling.
- Basic EWMH client list, active-window, maximize/hidden state, and four
  workspaces, including desktop switching requests from `dtpanel`.
- Dock and desktop window recognition and screen work-area reservations from
  `_NET_WM_STRUT_PARTIAL` or `_NET_WM_STRUT`.
- Initial `_MOTIF_WM_HINTS` function/decoration handling and transient-window
  defaults, workspace inheritance, stacking, and grouped state transitions.
  Minimizing, restoring, and withdrawing a transient leader applies to the
  full transient subtree, matching the core MWM state model.
- Initial `_MOTIF_WM_HINTS` input-mode parsing for primary-application,
  full-application, and system-modal focus restrictions.
- Initial Alt+Tab window cycling and Alt+F3/F4/F5/F9/F10 window actions
  using the standard Mod1 and Mod2 modifier assignments.
- Typed X Resources plus `.mwmrc` menus, key/button bindings, include files,
  keyboard menu navigation, executable actions, and client-command integration.
- Multi-screen startup through `--multiscreen` and `--screens`, with separate
  root ownership, Motif/EWMH protocol properties, selection ownership, and
  per-screen session snapshots when multiple screens are managed.
- Graceful shutdown on `SIGINT`, `SIGTERM`, `SIGHUP`, and `SIGQUIT`, routed
  through the X11 event loop so managed clients are reparented and the local
  session snapshot is saved.
- `f.quit_mwm` and `f.restart` use the same orderly release path; restart relaunches
  the original command line after all managed screens have shut down.
- Explicit and pointer focus policies, keyboard/pointer colormap policy,
  auto-raise, focus priority, transient modal focus, and focus traversal.
- Basic workspace icon boxes with Cairo grid rendering, click-to-restore
  behavior, title updates, and client pixmap or named XBM/XPM images.
- Configured icon placement with primary/secondary grid directions, reverse
  position lookup, nearby vacant-cell search, and grid-aware `f.pack_icons`.
- Initial interactive client placement with pointer and keyboard grabs, live
  move feedback, Enter to accept, and Escape to restore the starting position.
- WSM workspace occupancy/presence hints, multi-workspace clients, CDE
  `_DT_WM_REQUEST` actions, `_DT_WORKSPACE_HINTS`, session snapshots, and
  restart restoration from client IDs, commands, geometry, and state.
- Motif client-command define/include/remove/enable/disable/rename/invoke and
  request handling, with dynamic root/window menu items and X11 selection
  transport for `TARGETS`, `MULTIPLE`, and Motif CCI targets.
- Extended EWMH state/action support: close, restack, move/resize, frame
  extents, ping, fullscreen, above/below, modal, urgency, and allowed actions.

This is not yet a full replacement for `mwm` or CDE `dtwm`. The complete
historical `.mwmrc` grammar and X Resources semantics, Motif Xt menu
compatibility, icon loading and icon-box behavior, focus and stacking edge
cases, multi-screen behavior, XSMP lifecycle, and ICCCM/EWMH/CDE protocol
parity still need to be completed and validated.

## GTK, Qt and browser windows

dtwm draws the frame of every window. dtsession-swift asks the toolkits not
to draw their own (`GTK_CSD=0`, `MOZ_GTK_TITLEBAR_DECORATION=system`, and
`QT_QPA_PLATFORMTHEME=gtk3` when Qt's GTK theme plugin is installed).

- A window that still draws its own frame (client-side decorations) and keeps
  an invisible shadow around it is maximized and made fullscreen by its
  visible part: dtwm reads `_GTK_FRAME_EXTENTS` and follows its changes.
- To give such a window a CDE frame anyway, turn off its decoration hints by
  class. It may then show two title bars, its own and dtwm's:

      Dtwm*Google-chrome*useClientDecorationHints: False

- In Chrome and Chromium, "Use system title bar and borders" in the appearance
  settings makes them use the dtwm frame.

## Structure

The Swift package exposes `dtwm-swift` for the CDE window-manager behavior
and `mwm-swift` for the Motif identity. CDE installs both beside the original
C executables; neither Swift product replaces the C binary.

- `DtwmCore` contains shared window geometry, size constraints, workspace state,
  and workspace commands without X11 dependencies.
- `Dtwm` owns the X11 event loop and managed windows. `FrameRenderer` draws
  decorations using Cairo; `CdeWorkspaceBridge` exposes the shared workspace
  state through the Motif/CDE workspace properties and accepts
  `f.goto_workspace` requests. EWMH and CDE workspace switching use the same
  state rather than separate implementations.
- The original C `mwm` (https://github.com/cdesktopenv/mwm) is the reference for Motif window management;
  `../ude/dtwm` contains the reference for CDE-specific behavior.
