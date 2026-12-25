# dtcreate-swift

Create Action: makes an action for the desktop and the datatypes it opens.
It replaces `cde/programs/dtcreate`.

```sh
swift build
swift test
.build/debug/dtcreate [~/.dt/types/Name.dt]
```

Saving the action "My Viewer" writes:

- `~/.dt/types/My_Viewer.dt`: the action, and for every datatype its
  DATA_ATTRIBUTES, DATA_CRITERIA and the Open and Print actions;
- `~/My_Viewer`: the executable file that starts the action;
- `~/.dt/icons/My_Viewer.*`: the icons, when they are not in the icon
  search path.

Then the action database is read again (ReloadActions).

`DtCreateCore` knows no X11: the action and its datatypes, the definition
file with its "$KEY" number (the same number as in C, so files made by the
C program can be opened), the conversion of `$1` to `%Arg_1%`, the checks
and the icon files.

`dtcreate` is the window: name, icons, command, help text and window type;
"Advanced" adds the prompt, the datatypes and the drop choice. The datatype
and characteristics dialogs, the icon chooser and the file selection
(`FileSelectionForm` in cde-swift/Sources/Platform/CDEMotifBridge) are as in C.

## Different from C

| C | here |
|---|---|
| a file changed by hand could not be opened | it can, after a question |
| the action icon in the file was the label, with its spaces | the name with "_", as the icon files |
| an icon outside the search path gave a warning | its files are copied to ~/.dt/icons |
| PNG and SVG icons were not shown | they are, beside .pm and .bm |
| a datatype name with spaces was taken | it is refused: the database cannot read it |
| Help opened the help volume | an About message |
| -s session file kept size and the Advanced state | the session restarts the program with its file |
| "Show Monochrome Icons" | not there; icons are shown in color |
