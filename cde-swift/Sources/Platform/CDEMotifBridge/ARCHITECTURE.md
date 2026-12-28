# Motif Swift architecture

## Package layers

The package is split into a small Motif toolkit and the window manager that
uses it. Dependencies point downwards only:

```text
     Dtwm (window manager)          dtpanel (../../Apps/dtpanel)
        │        │                        │
        │        ▼                        ▼
        │     MotifDesktop  ◀─────────────┘   launch menu model, app catalog,
        │        │      │                     icon theme cache
        ▼        ▼      ▼
     DtwmCore  MotifControls   DtPanelCore (../dtpanel-core-swift)
     (models)    │    │        .fp model, layout, .desktop catalog, icons
                 ▼    ▼
          MotifX11  MotifGraphics
              │          │
              ▼          ▼
             CX11     MotifTheme, CCairo
```

`DtPanelCore` lives in its own package so that both dtwm and the standalone
dtpanel can depend on it and dtpanel can depend on the Motif libraries
without a package cycle. `CX11` and `CCairo` are exported as products so the
clients share one definition of the C types.

| Module | Role | Knows about |
|---|---|---|
| `MotifTheme` | colors and metrics (`RGBColor`, `WindowPalette`) | nothing |
| `DtwmCore` | MWM policy, resources, `.mwmrc`, geometry, workspaces, WSM codec, EWMH window types | nothing (pure Swift, unit tested) |
| `MotifX11` | X11 runtime: `X11EventLoop`, `TimerScheduler`, `MainThreadMailbox`, `XEventRouter`, `AtomTable`, `XProperties`, protocol constants | Xlib |
| `MotifGraphics` | Cairo rasterization and upload: `RasterSurface`, `XImageBlitter`, `PixelRect`/`DamageRegion`, `CairoDrawing`, `CairoFonts`, `ColorResolver`, `ParallelRaster` | Xlib, Cairo, theme |
| `MotifControls` | controls: `ControlWindow` (retained window), `Controls` painters (dialog chrome, push button, check box, text field, menu rows), `ControlStyle`; `CascadeMenu` (start menu with banner, cascades, keyboard); `PanelControls` (Launch button, two-line LCD clock, `SevenSegment`) | the three layers above |
| `MotifDesktop` | desktop shell pieces shared by both panels: `LaunchMenuModel` (standard Launch menu structure), `DesktopIconCache` (icon lookup and decoding on worker threads), `DesktopLauncher` | MotifControls, DtPanelCore |
| `MotifDtSvc` | what actions show (`ActionDialogs`: questions, errors) and the workspaces for other programs (`WorkspaceClient`) | MotifControls, DtSvc (../dtsvc-swift) |
| `Dtwm` | the window manager: X11 protocol handling, frames, front panel, CDE integration, WM dialogs | everything above |

`MotifX11`, `MotifGraphics`, `MotifControls`, `MotifTheme` and `DtwmCore` are
exported as libraries, so other Swift CDE clients can use the same event loop,
rasterizer and controls. The original C sources and their CMake build
were removed; they are available in the git history.

## Source layout

```text
Sources/
├── MotifTheme/              # palette and theme metrics
├── DtwmCore/
│   ├── Mwm/                 # resources, parser, actions, geometry, policy, EWMH types
│   └── CDE/                 # workspace models and WSM wire codec
├── MotifX11/                # event loop, timers, mailbox, router, atoms, properties
├── MotifGraphics/           # raster surfaces, XPutImage blitter, Cairo helpers
├── MotifControls/           # ControlWindow, Controls, CascadeMenu, PanelControls
├── MotifDesktop/            # Launch menu model, icon cache, launcher
├── CXext/                   # SHAPE + SYNC extension headers
└── Dtwm/
    ├── App/                 # entry point, signals, X error handlers, locale
    ├── Session/             # XSMP (libSM/ICE) adapter
    ├── WindowManagement/    # WindowManager and its responsibility extensions
    ├── Decorations/         # frame rasterization (strip cache), move/resize feedback
    ├── Icons/               # icon windows, icon box, XPM/XBM cache
    ├── Dialogs/             # window menu, rename, workspace presence, about
    ├── FrontPanel/          # panel controller and view
    └── CDEIntegration/      # workspace bridge and WSM selection transport
```

### WindowManager by responsibility

`WindowManager.swift` holds only state, startup, the run loop and shutdown.
Behavior lives in extensions, one file per responsibility:

| File | Responsibility |
|---|---|
| `WindowManager+Events` | X event dispatch, MapRequest/ConfigureRequest/PropertyNotify/ClientMessage |
| `WindowManager+EWMH` | window types, `_NET_WM_MOVERESIZE`, `_NET_MOVERESIZE_WINDOW`, fullscreen, sticky, initial `_NET_WM_STATE`, showing-desktop, supporting-WM window, screen resize |
| `WindowManager+Extensions` | SHAPE (shaped frames) and SYNC (`_NET_WM_SYNC_REQUEST` resize back-pressure) |
| `WindowManager+Lifecycle` | adopt, frame, load ICCCM hints, close requests, unmanage |
| `WindowManager+Geometry` | frame geometry, ConfigureNotify, maximize, placement, work area |
| `WindowManager+Decorations` | invalidate/commit/present frame decorations, move/resize feedback |
| `WindowManager+Focus` | activation, focus policy, cached WM_PROTOCOLS / WM_HINTS input |
| `WindowManager+Colormaps` | ICCCM colormap focus (colormaps cached per window) |
| `WindowManager+Iconify` | minimize, restore, icons |
| `WindowManager+Stacking` | stacking order, transient families |
| `WindowManager+Properties` | ICCCM/EWMH property readers and writers |
| `WindowManager+Workspaces` | workspaces, visibility, workspace presence |
| `WindowManager+Input` | pointer/keyboard bindings, interactive move/resize |
| `WindowManager+Actions` | MWM `f.*` functions |
| `WindowManager+Dialogs` | window menu and WM dialogs |
| `WindowManager+ClientCommands` | `_MOTIF_WM_*_COMMAND` protocol |
| `WindowManager+Selections` | WM selections, CDE WSM protocol |
| `WindowManager+Session` | session snapshot and persistence |
| `WindowManager+FrontPanel` | built-in front panel integration |

`ManagedWindow` and `InteractionState` hold the shared WM types.

## Protocol coverage

Beyond the core ICCCM set, the WM implements:

- **ICCCM 4.1.5**: a denied or no-op ConfigureRequest is answered with a
  synthetic ConfigureNotify (Java AWT and Motif clients wait for it);
  `XUrgencyHint` maps to demands-attention.
- **EWMH**: `_NET_SUPPORTING_WM_CHECK` on a dedicated child window,
  `_NET_WM_WINDOW_TYPE` (normal, dialog, utility, toolbar, menu, splash,
  notification, popup/dropdown menu, tooltip, combo, dnd, dock, desktop),
  `_NET_WM_MOVERESIZE` (client-side decorations: GTK header bars, browsers),
  `_NET_MOVERESIZE_WINDOW` with gravity/flags, fullscreen without frame,
  sticky, skip taskbar/pager, initial `_NET_WM_STATE`, `_NET_SHOWING_DESKTOP`,
  `_NET_DESKTOP_GEOMETRY`/`_VIEWPORT`, extended allowed actions.
- **Screen resize** (RandR, WSLg, VNC): root ConfigureNotify updates Xlib's
  cached screen size, the panel, struts, work area, maximized and fullscreen
  windows, and pulls off-screen windows back.
- **SHAPE**: frames of shaped clients follow the client's bounding region
  plus the title bar.
- **SYNC**: `_NET_WM_SYNC_REQUEST` throttles interactive resize to the speed
  at which the client actually repaints (timeout 120 ms for silent clients).

`tools/ewmhcheck` verifies these against a running WM.

## Event loop and threading

All Xlib calls and all WM state are confined to one thread, the X thread
that runs `X11EventLoop`. An iteration has three phases:

1. **Dispatch** events already read from the socket
   (`XEventsQueued(QueuedAfterReading)`, which does not flush). Consecutive
   `MotionNotify` events for the same window collapse into the newest one,
   and so do consecutive `ConfigureNotify` events: only the final geometry
   of an interactive resize reaches layout and drawing.
   Expose events of widgets go through `XEventRouter` (one hash lookup) and
   are repaired from retained pixels.
2. **Commit** (`WindowManager.commitBatch`): repaint every invalidated frame,
   refresh the front panel once, and flush the connection with one write.
3. **Wait** in `poll()` on the X connection, extra sources (XSMP) and the
   `MainThreadMailbox` pipe, until the next `TimerScheduler` deadline. An
   idle WM does not wake up. The poll timeout plays the part of timerfd or
   `EVFILT_TIMER`. Deadlines are `CLOCK_MONOTONIC` nanoseconds
   (`MonotonicClock`), so the event loop, the timers and the mailbox use no
   Foundation, no `RunLoop` and no `DispatchQueue`, and a wake-up allocates
   nothing: the `pollfd` array is reused, and the mailbox swaps two
   preallocated queues under a `pthread_mutex`.

Load distribution:

- **Decoration rasterization** runs on up to four cores (`ParallelRaster`) when a
  batch has enough pixels to pay for waking worker threads (workspace
  switch, tiling, many frames); a single title bar is painted inline. Each
  worker owns one `DecorationRaster`. Cairo image surfaces and the shared
  `CairoFonts` faces are thread-safe.
- **Client back-pressure**: during interactive resize the WM waits for the
  client's SYNC counter before sending the next size, and otherwise applies
  at most 60 steps per second. Slow clients get fewer, larger steps instead
  of a growing queue.
- **Moves and titles**: a drag applies the newest pointer position at most
  60 times per second, however often the mouse reports. A new title is
  painted at once and then at most ten times per second.
- **Threads**: work off the X thread uses `CDEWork`: `BackgroundWork` for jobs
  with an end, `SerialLoop` for work in order, timers and descriptors, and
  `SignalWatcher` for signals. Their threads exist only while there is work.
- **Session persistence**: the snapshot is built on the X thread from cached
  values; JSON encoding and file writes run on the `fileLoop`, a `SerialLoop`.
- **Round trips removed from hot paths**: atoms are interned in one batch at
  startup, frame geometry comes from `lastAppliedGeometry` (drags used to
  query the server twice per motion event), colormaps, protocols, input hints
  and session identity are cached and invalidated by the matching events.
- Worker results come back through `MainThreadMailbox.post`. Workers never
  call Xlib.

## Rendering pipeline

Handlers never draw. `draw(managed)` only marks the frame dirty, so any
number of state changes in one batch cost one repaint:

1. `DecorationRenderer.key(...)` resolves resources into a `DecorationKey`.
   Color names go through `ColorResolver` (one `XParseColor` per name).
2. `DecorationRaster` keeps four strips (title bar, left, right, bottom),
   each with its own `StripKey` containing only what affects its pixels.
   A title change or a pressed button repaints the title strip only; a
   vertical resize repaints the side strips only; a horizontal resize the
   top and bottom only. The area under the client is never painted.
3. `XImageBlitter` uploads only repainted or moved strips with core
   `XPutImage`. Frames use `NorthWestGravity`, so the server keeps their
   pixels on resize; Expose re-uploads cached strips without rasterizing.

Widgets use `MotifControls.ControlWindow`: pixels are retained client-side,
`invalidate(rect)` + `commit()` repaint and upload only damaged rectangles
(menu hover: two rows; typing in the rename dialog: the entry field), and
Expose is a plain re-upload. The front panel also re-uploads its retained
raster on Expose instead of redrawing. Nothing uses XRender Pictures, which
removes the `BadMatch`/`RenderBadPicture` failure class described in
`issue-16-12-2026.md`.

Frames are created with the body color as background pixel, so the server
never shows black while a frame or client repaints.

### Widget tree, damage and the Motif look

`FormWindow` keeps its controls in a `WidgetTree`: one
`ContiguousArray<WidgetNode>` arena where every control is a `WidgetID`
(`UInt32`) and parent, first child and next sibling are indices. Painting,
hit testing and Tab order walk these value types depth-first without
recursion, a stack or reference counting. The control objects keep only
behaviour and sit in a side table indexed by the same id. `add(_:in:)`
nests controls in a box; hiding or disabling the box hides or disables
what is inside.

`DamageRegion` merges rectangles that overlap or touch (a pressed button
and its focus ring become one repaint). `ControlWindow` repaints each
merged rectangle with a Cairo clip, and `FormWindow` draws only the
controls whose frame meets that clip (`CairoDrawing.clipBounds`).

Painters draw on whole pixels. `CairoDrawing.fill`, `bevel` and the
`crisp` helper turn antialiasing off (`CAIRO_ANTIALIAS_NONE`), which keeps
1 and 2 pixel edges sharp and skips coverage computation. `ThemeCache` is
the flyweight for what used to be rebuilt in every `draw()`:

- `BevelColors` (top shadow, bottom shadow, select/arm) derived from one
  background by Motif's `XmeGetDefaultThreeDColors` rules;
- the gradient patterns of title bars and buttons;
- the 50% insensitive stipple, a 2x2 `CAIRO_FORMAT_A8` surface repeated
  with `CAIRO_EXTEND_REPEAT`.

### Launch menu and panel widgets

`CascadeMenu` opens one `ControlWindow` per level: the first level carries
the vertical banner, cascades open on hover to the right (flipping left at
the screen edge), and moving the highlight repaints two rows. While open it
holds the pointer and keyboard grab; the owner forwards ButtonPress,
ButtonRelease, MotionNotify and KeyPress and acts on the returned outcome.
Icons come from `DesktopIconCache`: lookup (CDE icons, hicolor, Adwaita,
pixmaps), SVG/PNG/XPM decoding and scaling run on a utility queue with
`BackgroundWork.parallel`, and only finished Cairo surfaces reach the main thread
through `MainThreadMailbox`, so opening a menu never waits for the disk.

The Launch button (S-curved right edge) and the two-line LCD clock are
`PanelControls` painters. dtwm draws them into the panel raster; dtpanel
draws them with Cairo on its Xlib back buffer (`XCanvas.withCairo`), so both
panels are identical.

## Tests and performance tools

- `swift test`: `DtwmCore` unit tests.
- `tools/` contains X11 test drivers for Xephyr, Swift executables of this
  package (`swift build --product ewmhcheck`, ...):
  - `ewmhcheck` / `run-ewmhcheck.sh`: ICCCM/EWMH conformance, SHAPE, SYNC
    setup, screen resize via `xrandr`.
  - `wmstress` / `run-wmstress.sh`: map, resize and close windows in
    rounds; reports latency and WM CPU time.
  - `wmclose` / `run-apps-close.sh`: press the frame X button of real CDE
    apps; checks that the WM and X server survive.
  - `xshot`: PNG screenshot of the root window (written by Cairo).

## Refactor boundaries

Keep one primary public type per file. Generic X11 plumbing belongs in
`MotifX11`, pixel work in `MotifGraphics`, reusable widgets in
`MotifControls`, decisions that do not need X in `DtwmCore` (with tests), and
visual choices in `MotifTheme`/`ControlStyle`. `WindowManager` remains the
orchestration point; add behavior as a focused extension file. Split large
files in behavior-preserving steps, with a successful Swift build and the
Xephyr checks above after each step.
