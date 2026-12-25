# dtstyle

The Style Manager in Swift. It replaces `cde/programs/dtstyle`.

```sh
swift build
swift run dtstyle                     # the window with the icons
swift run dtstyle -open color,screen  # and some dialogs
swift test
```

## What the dialogs change

| Dialog | Where it goes |
| --- | --- |
| Color | `*0*ColorPalette`, `*0*ColorUse`, `*background`, `*foreground`; palettes in `~/.dt/palettes` |
| Font | The font resources, and `_DT_SM_FONT_INFO` for the session |
| Backdrop | `~/.dt/dtfile/desktop.json`, which `dtfile -desktop` paints and watches |
| Keyboard, Beep, Mouse | The X server at once; `_DT_SM_KEYBOARD_INFO`, `_DT_SM_AUDIO_INFO`, `_DT_SM_POINTER_INFO` |
| Screen | `XSetScreenSaver`, `_DT_SM_SCREEN_INFO`, the saver list and the times of the session |
| Window | Resources of `dtwm`, which is then asked to restart |
| Startup | The state of the session |

Resources are merged into `RESOURCE_MANAGER` and `_DT_SM_PREFERENCES`. `dtsession` saves them and the
`_DT_SM_*_INFO` properties. Without a session manager the settings hold until the X server ends.

## Layout

| Target | What |
| --- | --- |
| `DtStyleCore` | Palettes, fonts and the formats of all settings. No X11, with tests. |
| `dtstyle` | `StyleApp` (shared state, resources), `SessionClient` (the session protocol), a class for each dialog. |

The controls (sliders, lists, radio buttons, forms, messages) are in `MotifControls` of `cde-swift/Sources/Platform/CDEMotifBridge`.

## Different from C

| C | Here |
| --- | --- |
| Palettes change the colours at once on 8-bit displays | Always from the next session: there are no such displays left |
| A backdrop for each workspace, from `.pm` and `.bm` files | One picture for the desktop, from the directories that `dtfile` uses |
| The font preview uses the fonts of the X server | It shows the size with the fonts that the Swift programs draw with |
| `-session` files remember the open dialogs | `WM_COMMAND` has them as `-open`; `-session` is accepted and ignored |
| Savers come only from `DTSCREENSAVERLIST` | Without it, all `StartDtscreen…` actions |
| Menu bar and Help buttons | None. Escape or Close ends the program |
| Internationalization dialog (input methods of `dtimsstart`) | Not ported |

## Not there yet

`dtsession` in Swift does not start savers or the lock when the time is up (see its `TODO.md`). The Screen
dialog stores the choice and the preview works, but the X server only blanks the screen for now.
