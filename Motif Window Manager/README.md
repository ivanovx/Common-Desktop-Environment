# dtwm-swift

Swift + Cairo reimplementation of the CDE Motif window manager. This package is
kept in the Motif Window Manager directory alongside the original C sources,
which remain available for reference.

## Build and test

Requires Swift 6, X11 development headers, Cairo with Xlib support, and
`pkg-config`.

```sh
swift test
swift build -c release
```

Run it only inside a test X server/session, for example Xephyr:

```sh
Xephyr :2 -screen 1280x800 &
DISPLAY=:2 swift run dtwm
```

## First slice (not yet build or runtime verified)

- X11 root-window ownership, existing-window adoption, reparenting, and
  MapRequest/ConfigureRequest handling.
- Cairo-rendered blue-violet gradient title bars, beveled frames, and
  circular minimize/maximize/close controls.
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

This is not yet a full replacement for CDE `dtwm`. The `.mwmrc`/X Resources
configuration parser, complete CDE workspace/session/IPC behavior, window
menus, complete transient/modal and Motif hint handling, complete ICCCM/EWMH
behavior, and aspect constraints still need to be ported and validated.

## Structure

- `DtwmCore` contains shared window geometry, size constraints, workspace state,
  and workspace commands without X11 dependencies.
- `Dtwm` owns the X11 event loop and managed windows. `FrameRenderer` draws
  decorations using Cairo; `CdeWorkspaceBridge` exposes the shared workspace
  state through the Motif/CDE workspace properties and accepts
  `f.goto_workspace` requests. EWMH and CDE workspace switching use the same
  state rather than separate implementations.
- `clients/mwm` remains the reference for Motif window management;
  `../ude/dtwm` contains the reference for CDE-specific behavior.
