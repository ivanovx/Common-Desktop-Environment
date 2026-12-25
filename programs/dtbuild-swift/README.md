# dtbuild-swift

Tools that run while CDE is built. They replace the C helpers of the old tree.

| Tool | Replaces | What it does |
|------|----------|--------------|
| `dtmerge` | `programs/localized/util/merge` (merge.c, MsgCat.c) | Merges the messages of a `.tmsg` file into app-defaults, types and palettes (`%|nls-N-comment|`). |
| `dtcpp` | `util/tradcpp` (NetBSD tradcpp 0.5.3) | The `GENCPP` of configure. It turns the `.src` templates (types, session files, dtopen, dtprintegrate) into data. |

`dtcpp` takes the options the build uses: `-P`, `-C`, `-D`, `-U`, `-I`,
`[input [output]]`. It handles `#define` (plain and with parameters), `#undef`,
`#if`/`#ifdef`/`#ifndef`/`#elif`/`#else`/`#endif`, `#include`, `#line`,
`#error`, `#warning` and `#pragma`, with tradcpp's traditional rules:
- parameters are replaced inside quotes;
- a function-like macro written without arguments stays as its name;
- blank lines are not written;
- comments are dropped unless `-C` is given.

Checked against the C tradcpp: all 72 `.src` templates give the same bytes,
with and without `-C`, from a file and from CRLF stdin, as do edge cases
(macros with arguments spread over lines, `defined`, nested comments, errors
and their exit status).

## Different from C

| | tradcpp | dtcpp |
|---|---|---|
| Dependency output (`-M`, `-MD`, …), `-include`, `-imacros`, `-isystem` and other path options | supported | not supported (the build does not use them) |
| Diagnostics | `file:line:column:` | `file:line:` |
| `>>` of a negative number | C bit tricks | arithmetic shift |

```sh
swift build -c release
swift test
```
