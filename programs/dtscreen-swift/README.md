# dtscreen

The screen savers of the desktop, in Swift. It replaces `cde/programs/dtscreen`.

```sh
swift build
swift run dtscreen -create -mode qix   # in a window of its own
swift test
```

Modes: `hop`, `qix`, `image`, `life`, `swarm`, `rotor`, `pyro`, `flame`, `worm`, `blank`, `random`.
`dtscreen -help` lists the options; the resources are those of the class `Dtscreen`.

## How it is used

A program that shows savers (the session manager, or the preview of `dtstyle`) starts one with

    DTSAVERINFO="<number> <count> <window> ..."

where the windows are in hexadecimal. `dtscreen` draws in all of them and answers with a
`_DT_SAVER_REGISTER` message that names the number and a window of its own. `XKillClient` on that
window ends the saver.

## Layout

| Target | What |
| --- | --- |
| `DtScreenCore` | The savers, the options and the colours. No X11: savers draw on a `Canvas`. |
| `dtscreen` | Windows, GCs and the loop. |

## Different from C

| C | Here |
| --- | --- |
| The savers call Xlib and share global state | Each saver is an object for one window, and is tested without a display |
| A saver stops with an X error message when its window goes | It ends quietly |
| Waits with `usleep` | Waits for the next frame or an event |
