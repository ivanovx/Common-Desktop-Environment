# dthello-swift

A message over the whole screen while the desktop starts. It goes away when
the window manager takes its first window, or after the timeout. It replaces
`cde/programs/dthello`.

```sh
swift build
swift test
.build/debug/dthello -string "Starting..." -file /etc/motd -timeout 30
```

`DtHelloCore` has the options, the text and the sizes; `dthello` has the
window. With the logo of the desktop installed it shows the logo, the text and
"Written in Swift"; without it, only the text. The resources (`vfont`, `vbackground`, `vforeground`, `xoffset`,
`string`, `file`, `timeout`, class `Dthello`) work as before.

## Different from C

| C | here |
|---|---|
| X font sets | the desktop font; of `-font` only the size counts |
| SIGALRM ends the program | the event loop has an end time |
| the text stands still behind a slow file | files are read before the window shows |
