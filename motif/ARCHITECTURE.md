# Motif Swift architecture

## Package layers

The Swift package exposes three distinct areas:

- `DtwmCore` contains the Motif window-manager policy, resource/configuration
  parsing, geometry and state models, plus CDE workspace/WSM data models. It is
  independent of X11 drawing, panel UI and theme rendering.
- `MotifTheme` owns theme colors and metrics. It is a leaf module that can be
  consumed by window chrome, dialogs and panel controls without importing WM
  state or X11 APIs.
- `Dtwm` is the Linux/X11 adapter and executable layer. It owns event dispatch,
  window lifecycle orchestration, Cairo/Xlib rendering, CDE integration, panel
  controllers and dialogs. It depends on `DtwmCore`, `MotifTheme`, system X11
  bindings and `DtPanelCore`.

Dependency direction is `Dtwm` → `DtwmCore` / `MotifTheme` / platform adapters.
Core policy must not call into rendering, panel or X11 implementation modules.
The original C sources under `clients/` remain reference material and are not
compiled into the default Swift products.

## Source layout

```text
Sources/
├── DtwmCore/
│   ├── Mwm/                 # MWM resources, parser, actions, geometry, policy
│   └── CDE/                 # workspace models and WSM wire codec
├── MotifTheme/              # shared palette and theme metrics
└── Dtwm/
    ├── Runtime/             # entry point, X11 loop, session/locale adapters
    ├── WindowManagement/    # X11 window-manager orchestration
    ├── Rendering/           # Cairo/X11 frames, icons and feedback
    ├── FrontPanel/          # panel controller and view
    ├── Dialogs/              # menus and interaction dialogs
    └── CDEIntegration/      # workspace bridge and WSM selection transport
```

SwiftPM discovers source files recursively. CDE's Automake dependency list
tracks the categorized Swift sources as well, so changes under these folders
trigger the Swift build.

## Refactor boundaries

Keep one primary public type per file when adding new code. Keep Xlib calls at
the `Dtwm` boundary, move reusable decisions into `DtwmCore`, and put visual
choices in `MotifTheme`. `WindowManager` remains the orchestration point; new
window lifecycle, focus, stacking, property and task-list behavior should be
implemented in focused collaborators before extending it. Split existing large
files by responsibility in behavior-preserving steps, with a successful Swift
build and Xephyr smoke test after each extraction.
