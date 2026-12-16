# dticon-swift

Swift rewrite of the CDE icon editor. The original C/Motif sources in
`cde/programs/dticon` remain available as a behavioral reference; editor logic, canvas,
tools, undo stack, and image import/export are implemented in Swift. The small
C bridge only asks librsvg/Cairo to rasterize SVG files.

The editor opens and saves SVG, XPM/PM, and XBM/BM icons. XBM transparency uses
the CDE companion mask convention (`<name>_m.bm`). It includes pencil, line,
rectangle, ellipse, polygon/polyline, flood fill, erase, color pick, custom
hex colors, area selection and cut/copy/paste, resize, rotate/flip, grid and
hotspot editing.
Open and Save As accept a path in the prompt at the bottom of the window;
keyboard shortcuts are Ctrl+N/O/S/Z/X/C/V. Escape closes the editor.

SVGs under `icons/{actions,categories,devices,emblems,emotes,mimetypes,places,status}`
are installed under `$(CDE_DATA_TOP)/appconfig/icons/C/<category>`. Swift panel
icon lookup searches those categories by icon basename, so application
launchers and category entries can use the same global collection. Runtime
lookup also honors `DTICON_ICON_DIR`, `CDE_CONFIGURATION_TOP`, and
`CDE_DATA_TOP`.

Building requires Swift 5.9 or newer, X11 and Cairo development files, and
librsvg for SVG rasterization (`libx11-dev`, `libcairo2-dev`, and
`librsvg2-dev` on Debian-family systems). The bridge loads librsvg dynamically,
so its headers are not needed by the compiler, but the package is needed at
runtime for SVG icons.
