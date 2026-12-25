# dtterm Swift migration status

## Swift implementation present

- `DtTermCore` parses incremental UTF-8 PTY streams and models terminal cells,
  cursor movement, tab stops, erasing/inserting/deleting cells and lines,
  scrolling regions, DEC line drawing, save/restore, DECALN, DSR/DA, REP, SGR
  (ANSI, 256-color and RGB), alternate screen, application cursor/keypad modes,
  mouse modes, bracketed paste, OSC titles and DCS discard through ST. The
  screen tracks soft wraps, reflows on resize and follows `saveLines`.
- Unicode input uses Swift `Character` extended grapheme boundaries for
  combining marks, Hangul, emoji modifiers, keycaps, regional indicators and
  ZWJ sequences. Cell width uses locale `wcwidth` plus cluster-level emoji
  adjustments. PangoCairo provides font fallback and script shaping.
- The terminal imports the new `MotifTheme` Swift product for shared control
  colors and metrics. It sets ICCCM class and resize hints so `dtwm-swift`
  manages it as a normal X11 client. Its menus/dialogs remain custom Swift
  Xlib/Pango drawings; the new Motif project provides the window manager and
  shared appearance layer, not a general Motif widget toolkit.
- XIM is opened where available through Xlib symbols resolved from Swift, with
  UTF-8 key lookup and a legacy `XLookupString` fallback. No XIM C shim is
  built. X resources preserve instance/class paths, wildcard
  matches, file order, line continuation and escaped values. Common window,
  font/color, rows/columns, scrollback, menu/scrollbar, bell, blink, wrapping,
  login shell and application cursor/keypad resources are applied.
- X11 PRIMARY/CLIPBOARD support includes TARGETS, UTF8_STRING, TEXT, STRING,
  COMPOUND_TEXT, MULTIPLE and TIMESTAMP. Large single-target transfers use
  ICCCM INCR. Mouse selection supports click/word/line selection, drag
  auto-scroll and scrollback selection.
- A Linux PTY launches a shell or command and propagates resize. The Autotools
  target builds and installs the Swift executable as `dtterm`; the C program
  remains available as a reference target.

## Remaining work

### VT/CDE and Unicode parity

- Compare every VT100/VT220 and CDE extension in the historical parser and
  buffer against Swift, including VT52, printer controls, character set
  designations, reports, unsupported/malformed sequences and exact DEC mode
  interactions. The current parser is not yet a proven full implementation.
- Validate grapheme widths for locale-specific, ambiguous-width and emoji
  sequences. Swift provides grapheme segmentation, but the terminal's column
  width rules still need a reference test matrix.
- Exercise reflow, full/partial-region scrolling, wide-cell edits,
  alternate-screen restore and saved-line behavior against the legacy suite.

### XIM, ICCCM and Motif resources

- Add inline XIM preedit/status rendering and verify composition with multiple
  input methods. Current XIM uses no-preedit/no-status styles and lets the input
  method handle composition externally.
- Harden ICCCM transfer handling for owner loss, timeouts, malformed INCR,
  concurrent transfers and property collisions. MULTIPLE currently rejects
  oversized sub-transfers instead of starting parallel INCR handshakes.
- Match full Xt/Xrm selector precedence and every `Dtterm.ad` resource and
  converter. The common terminal resources are read/applied; unported areas
  include color/visual/colormap policy, font-list aliases, translation tables,
  all options-dialog settings, logging controls and less-used widget resources.
- Finish CDE key bindings, menus, help topics, mnemonics, accessibility and
  localization, and complete mouse modifier/wheel/focus reporting.

### CDE process integration

- Port all remaining command-line options and aliases, utmp/wtmp, process-group
  job control, signal/reap edge cases, logging, disconnect recovery, session
  restore, terminal-server requests, and ToolTalk `SDtTerminal_New`/
  `DtTerminal_New` behavior.

## Verification gates

1. Build on Debian/Linux with X11, PangoCairo and development headers installed.
2. Run the legacy terminal regression suite for parser, editing, scrollback,
   resize, selection, XIM, visual bell and PTY lifecycle behavior.
3. Exercise COMPOUND_TEXT, MULTIPLE, TIMESTAMP and INCR against independent X11
   clients, including large and interrupted transfers.
4. Verify resources and window-management behavior in a session using
   `dtwm-swift` before removing the reference C program.

This host has not compiled or run the package. Treat this as an implementation
under migration until the Debian/X11 verification gates pass.
