# MWM / dtwm Swift migration roadmap

## Goal

Port the behavior of both `clients/mwm` and the CDE extensions in
`clients/dtwm` to Swift. Keep the original C programs buildable and runnable
alongside the Swift programs until feature parity is demonstrated. C libraries
such as Xlib, Xt, Motif, libSM, and libICE may remain system dependencies; the
window-manager policy, state machines, protocol handling, and user-facing
behavior belong in Swift.

## Current executable arrangement

- The original CDE build produces the reference C `dtwm`.
- The Swift package produces `mwm`, `dtwm`, and `dtwm-swift` from one Swift
  implementation. CDE installs `dtwm-swift` beside C `dtwm` for testing.
- `dtsession` can select `dtwm-swift`, sends the external Swift `dtpanel`, and
  waits for the Swift manager's `_DT_WM_READY` notification.
- The original Motif CMake build continues to provide the reference C `mwm`.

## Migration phases

### 1. Runtime selection and safe comparison

- [x] Keep C `dtwm` available when installing Swift `dtwm-swift`.
- [x] Keep Swift command names available through SwiftPM.
- [x] Allow `dtsession` to start the Swift binary and external panel.
- [x] Send the CDE ready handshake from the Swift manager.
- [ ] Record C and Swift executable paths, versions, and selected session
  manager in diagnostic output so test runs identify the implementation.

### 2. CDE Front Panel controllers and behavior

- [x] Load CDE `.fp` / `.dt` data through `DtPanelCore`.
- [x] Port front-panel actions, click policy, subpanels, and main-panel drops.
- [ ] Finish special control types, subpanel drop targets, help, and exact
  legacy action semantics.

### 3. XSMP and session persistence

- [x] Open and close a real libSM client connection from Swift through a narrow
  C callback-ABI bridge; keep save/shutdown decisions in Swift.
- [x] Poll the ICE descriptor with the X11 descriptor and dispatch incoming
  libICE messages to libSM.
- [ ] Complete save-yourself, save-complete, shutdown-cancelled, and die
  semantics, including phase handling and orderly client shutdown.
- [ ] Publish restart/clone/discard properties and the session client ID.
- [ ] Port CDE `dtwm.db` client geometry, workspace, iconic-state, proxy-client,
  and icon-position persistence. Keep local JSON snapshots as an optional
  development aid, not as the XSMP implementation.

### 4. MWM command, resource, and menu compatibility

- [ ] Complete `WmResource.c` / `WmResCvt.c` / `WmResParse.c` behavior, including
  resource converters, precedence, aliases, defaults, and screen-specific
  resources.
- [ ] Match historical `.mwmrc` parsing, menu semantics, function aliases,
  include handling, and command-line behavior.
- [ ] Port remaining window, icon, root, and client-command actions.

### 5. ICCCM, EWMH, Motif, and CDE/WSM parity

- [ ] Compare the C and Swift implementations for map/unmap/withdraw/destroy,
  transient trees, modal grabs, focus, stacking, colormaps, geometry hints,
  icon boxes, and multi-screen behavior.
- [ ] Port remaining CDE WSM wire protocol, workspace properties, presence,
  session manager messages, and front-panel integration.
- [ ] Match Motif window hints, decorations, graphics, menu interactions, and
  error recovery for edge cases.

### 6. Differential acceptance

- [ ] Run C `mwm` and Swift `mwm` in separate nested X servers against the same
  scripted client scenarios; compare protocol properties, geometry, focus,
  stacking, and exit/restart behavior.
- [ ] Run equivalent C `dtwm` and Swift `dtwm-swift` scenarios with CDE
  workspaces, `dtsession`, and `dtpanel` enabled.
- [ ] Mark a C subsystem complete only when its required scenarios pass or a
  deliberate, documented behavior difference is accepted.

## Immediate next work

Stabilize the existing window lifecycle, focus, stacking, and EWMH properties,
then complete the XSMP callback phases and restart properties. A first Swift
libSM/libICE connection and save/die callback bridge now exist, but the CDE
resource database behavior is still missing. The actionable backlog is in
`TODO.md`; C references are `clients/mwm/WmXSMP.c` and `clients/dtwm/WmXSMP.c`.
