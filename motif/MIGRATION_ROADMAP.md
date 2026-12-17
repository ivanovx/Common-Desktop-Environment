# MWM / dtwm Swift migration roadmap

## Goal

Port the behavior of both `clients/mwm` and the CDE extensions in
`clients/dtwm` to Swift. Keep original C sources as references and make their
builds explicitly opt-in for differential testing. C libraries
such as Xlib, Xt, Motif, libSM, and libICE may remain system dependencies; the
window-manager policy, state machines, protocol handling, and user-facing
behavior belong in Swift.

## Current executable arrangement

- The normal CDE `make`/`make install` path builds and installs Swift `mwm` and
  `dtwm` as the default commands, plus `mwm-swift` and `dtwm-swift` aliases.
- C `dtwm` is excluded from Automake. The legacy C `mwm` CMake target is
  disabled by default; enable it with `-DCDE_BUILD_LEGACY_MWM=ON` for reference
  testing.
- The Swift package produces `mwm`, `dtwm`, and `dtwm-swift` from one Swift
  implementation.
- `dtsession` can select `dtwm-swift`, sends the external Swift `dtpanel`, and
  waits for the Swift manager's `_DT_WM_READY` notification.

## CDE source-to-Swift ownership map

Use the following files as the parity reference set. The C files remain the
behavioral reference; a similarly named Swift file is not evidence of parity.

| C reference | Swift implementation | Main remaining checks |
| --- | --- | --- |
| `clients/dtwm/WmWrkspace.c`, `WmWinState.c`, `WmWinList.c`, `WmWinInfo.c`, `WmManage.c` | `DtwmCore/WorkspaceState.swift`, `Dtwm/WindowManager.swift`, `Dtwm/CdeWorkspaceBridge.swift`, `Dtwm/WorkspacePresenceDialog.swift` | Workspace lifecycle and occupancy, transient subtree operations, restart/adoption, property/list/taskbar/focus consistency, all workspace actions and failure cases |
| `clients/mwm/WmWsmLib/{pack,recv,send,disp,util,free}.c`, `clients/dtwm/WmWsm.c`, `WmProtocol.c` | `DtwmCore/WsmProtocol.swift`, `Dtwm/WsmSelectionTransport.swift`, `Dtwm/WindowManager.swift` | Request/reply byte parity, screen-local negotiation, all targets and error paths, callback/timeout lifecycle, WM state mapping, CDE root properties/actions |
| `clients/dtwm/{WmFP,PanelS,UI,Button,Clock}.c` | `Dtwm/FrontPanelController.swift`, `Dtwm/FrontPanel.swift`, `ude/dtpanel-swift/Sources/DtPanelCore` | Control-type and resource parity, panel modes/geometry/lock/autohide, full subpanel drops, help, session exit, slow/crashed panel behavior |
| `clients/dtwm/WmXSMP.c`, `WmIPC.c` | `Dtwm/SessionInterop.swift`, `Dtwm/X11EventLoop.swift`, `Dtwm/WindowManager.swift` | Full XSMP phases and properties, client lifecycle/timeouts, CDE `_DT_SM_*` messages and IPC, no event-loop stalls |
| `clients/dtwm/WmProtocol.c`, `WmHelp.c` | `Dtwm/WindowManager.swift`, `Dtwm/SessionInterop.swift` | CDE/Motif protocol targets, Help action/topic/locale/viewer fallback, TARGETS/MULTIPLE/TIMESTAMP semantics |
| `clients/dtwm/WmMultiHead.c` | `Dtwm/main.swift`, `Dtwm/WindowManager.swift` | Current per-X-screen management is not Xinerama monitor-head support; compare screen geometry, visual/depth, independent resources, restart and partial-screen failure |
| `clients/dtwm/WmOL.c` | No Swift equivalent | OpenLook hints/pushpin/decorations/menu interaction are unsupported; keep this explicit unless implementing the extension |
| `clients/dtwm/{WmImage,WmGraphics,WmBackdrop,WmIDecor,WmIconBox}.c` | `Dtwm/FrameRenderer.swift`, `IconWindow.swift`, `IconBitmapCache.swift`, `IconBox.swift` | Pixmap visual/depth/colormap conversion, fallback and mask semantics, backdrop resource lifecycle, icon-box parity and recoverable allocation failures |
| `clients/dtwm/{WmResParse,WmResource}.c` and related `WmResCvt.c`, `WmResNames.h`, `DataBaseLoad.c` | `DtwmCore/MwmConfiguration.swift`, `MwmResources.swift`, `MwmResourceSourceLoader.swift`, `ResourceDatabase.swift` | CDE resource names/converters/defaults, locale and per-screen/client precedence, dtwmrc extensions and malformed-input recovery |
| `clients/dtwm/{WmError,WmSignal}.c` | `Dtwm/WindowManager.swift`, `Dtwm/main.swift` | X error/IO recovery, destruction races, signals during grabs, children and resource cleanup, stable shutdown |

## Acceptance evidence required

- [ ] Keep C sources available for reference; build C `mwm` only with the explicit CMake opt-in, and use a separate legacy CDE build when comparing C `dtwm`.
- [ ] Add reproducible Xephyr scenarios for workspace lifecycle, WSM selection requests, panel startup/drop, XSMP save/restart, multiple screens, images/colormaps, Help and client destruction races.
- [ ] Capture and compare root/client X properties, selection reply bytes, focus, stacking, geometry, visibility, subprocess lifecycle and CDE session database contents.
- [ ] Record intentional differences and unsupported OpenLook extensions in `MIGRATION_STATUS.md`; mark a row complete only after its differential scenarios pass.

## Migration phases

### 1. Runtime selection and safe comparison

- [x] Make Swift `mwm`/`dtwm` the default installed commands; exclude legacy C window managers from the default build/install path.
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
